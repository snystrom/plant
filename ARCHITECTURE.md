# Architecture

## Overview

`plant` is an Emacs framework for authoring, organizing, and sharing spec documents. It provides a workspace system for managing collections of documents, a structured annotation system for human feedback on code and specs, and a modular format backend so users can work in org-mode, markdown, or any supported format.

`plant` is standalone but designed for compatibility with `agentsmith` (no agentsmith-specific code allowed). Connectors to external services (Jira, Linear, Notion, etc.) are implemented as separate packages.

## Core Concepts

| Term | Definition |
|---|---|
| **Workspace** | A directory containing one or more spec documents. The unit of organization. Lives in the plant content directory or registered to a project. |
| **Registration** | Moving a workspace from the plant content directory into a project directory. The project takes ownership; plant's store tracks the mapping. |
| **Format backend** | An implementation that handles document creation and annotation rendering for a specific format (org-mode, markdown). |
| **Note** | A structured annotation entry — typed feedback with optional code references. |
| **Keyword** | A status label on a note (QUESTION, BLOCKING, RESPONSE, TODO, etc.). User-extensible. |
| **Crossref** | A reference to source code: file path (project-relative) + line range. |
| **Crossref-source** | A crossref that also includes an inline copy of the referenced source code. |
| **Target** | The document/buffer where notes are inserted. Can be set per-project or per-buffer. |
| **Connector** | An external package implementing source (fetch) and/or sink (send) interfaces for external services. |
| **Store** | The metadata persistence layer. Tracks workspaces, registrations, and (future) connector references. |

## Directory Layout

```
~/plant/                              # workspace content dir (user-configurable)
├── feature-auth/                     # a workspace
│   ├── design.org
│   └── api-surface.org
└── q1-roadmap/                       # another workspace
    └── overview.org

<user-emacs-directory>/plant/         # metadata dir (e.g. ~/.emacs.d/plant/)
└── store.el                          # plant store (workspace index, registrations, config)

~/projects/my-app/                    # a project with a registered workspace
├── .dir-locals.el                    # sets plant-workspace-dir, plant-format, etc.
└── specs/                            # registered workspace (moved here from ~/plant/)
    ├── design.org
    └── ...
```

### Agentsmith Compatibility

When an agentsmith workspace sets `plant-workspace-dir` in its `.dir-locals.el`, child repositories (worktrees) inherit the variable via Emacs' dir-locals cascading. No agentsmith-specific code is needed.

```
workspace/                            # agentsmith workspace
├── .dir-locals.el                    # ((nil . ((plant-workspace-dir . "plans/"))))
├── plans/                            # plant workspace, inherited by child repos
│   └── design.org
├── repo_a/                           # inherits plant-workspace-dir from parent
└── repo_b/                           # inherits plant-workspace-dir from parent
```

A child repo may override with its own `.dir-locals.el` if it needs a different plant workspace.

## Subsystems

### 1. Workspace (`plant-workspace-*`)

Manages the lifecycle of workspaces.

**Operations:**
- `plant-workspace-create` — create a new workspace in the content directory
- `plant-workspace-list` — list all known workspaces (content dir + registered)
- `plant-workspace-find-file` — navigate to files within a workspace (delegates to projectile)
- `plant-workspace-register` — move a workspace from content dir to a project directory
- `plant-workspace-unregister` — release a workspace back to the content directory
- `plant-workspace-spin-out` — promote a subdirectory of a workspace into its own workspace

**Key variables:**
- `plant-workspace-content-dir` — root directory for unregistered workspaces (default: `nil`, user must set)
- `plant-workspace-dir` — buffer-local/dir-local, points to the active workspace relative to the project

**Registration flow:**
1. User calls `plant-workspace-register`, selects a workspace and a target project
2. Plant checks the project's `.dir-locals.el` for `plant-workspace-dir` (or uses global default)
3. Workspace directory is moved to the target location (with overwrite protection)
4. Store is updated: workspace entry records new path, registration status, project association
5. Unregistration reverses this: moves back to content dir, updates store

### 2. Store (`plant-store-*`)

Abstract persistence layer for plant metadata. All subsystems access metadata through the store interface, never directly reading/writing the backing storage.

**Interface:**
```elisp
;; Workspace operations
(plant-store-workspace-get id)           ; → workspace plist or nil
(plant-store-workspace-list)             ; → list of workspace plists
(plant-store-workspace-save workspace)   ; persist a workspace record
(plant-store-workspace-delete id)        ; remove a workspace record

;; Generic get/set for extensibility
(plant-store-get key)                    ; → value
(plant-store-put key value)              ; persist key-value pair
```

**Workspace record schema:**
```elisp
(:id "feature-auth"                      ; slug derived from directory name
 :name "feature-auth"
 :path "/home/user/plant/feature-auth"  ; current location on disk
 :registered-to nil                      ; project path, or nil if in content dir
 :format "org"                           ; format override, or nil for global default
 :created "2026-03-24"
 :metadata ())                           ; extensible plist for future use
```

**Default backend:** Elisp file (`store.el`) — reads/writes an alist. The interface is designed so a sqlite or other backend can be swapped in later without changing callers.

### 3. Format Backend (`plant-format-*`)

Provides format-specific document creation and rendering. Each backend implements a common protocol.

**Protocol (generic functions):**
```elisp
(plant-format-create-file backend name dir)
  ;; Create a new document in the given format. Returns the file path.

(plant-format-note-insert backend note target-buffer)
  ;; Insert a note entry into the target buffer.

(plant-format-crossref backend file-path start-line end-line)
  ;; Return a formatted crossref string.

(plant-format-crossref-source backend file-path start-line end-line source-text)
  ;; Return a formatted crossref-with-source string.

(plant-format-keyword-format backend keyword)
  ;; Return the formatted keyword string (e.g., "** QUESTION" in org).
```

**Configuration:**
- `plant-format-default` — global default format (e.g., `"org"`)
- Workspace override via store record `:format` field
- Dir-locals override via `plant-format` variable

**Resolution order:** dir-locals > workspace store record > global default

**Shipped backends:** `org`, `markdown`. Users may register additional backends.

**Extension point (future):** Document templates. The format backend's `plant-format-create-file` currently creates a minimal file. A future template system could intercept this to scaffold documents from reusable templates. The format protocol is designed to not preclude this.

### 4. Note (`plant-note-*`)

Structured annotation system for human feedback on code and documents. Independent of the workspace subsystem — works in any project — but defaults to workspace context when available.

**Core operations:**
- `plant-note-insert` — insert a note at point in the current target
- `plant-note-crossref` — select a region, insert a crossref (path + line range) into the target
- `plant-note-crossref-source` — select a region, insert a crossref with inline source into the target
- `plant-note-target-set-for-project` — set the note target file for the current project
- `plant-note-target-set-for-buffer` — set the note target file for the current buffer
- `plant-note-target-new` — create a new file (via format backend) and set it as the target

**Keywords:**
```elisp
(plant-note-keyword-register
 :name "question"
 :keyword "QUESTION")

(plant-note-keyword-register
 :name "blocking"
 :keyword "BLOCKING")

(plant-note-keyword-register
 :name "response"
 :keyword "RESPONSE"
 :subsection t)              ;; renders as a nested subsection, not a top-level entry
```

Built-in keywords: QUESTION, BLOCKING, RESPONSE, TODO. Users register additional keywords via `plant-note-keyword-register`.

**Target resolution:**
1. Buffer-local target (set via `plant-note-target-set-for-buffer`)
2. Project-local target (set via `plant-note-target-set-for-project`)
3. If a plant workspace is active: prompt to create a new target in the workspace

**Crossref paths** are always project-relative (relative to the projectile project root), never absolute.

### 5. Connector Interface (`plant-connector-*`) — FUTURE

> **Status:** Early design. Connectors need a dedicated planning cycle before implementation. The notes below capture directional thinking only.

Connectors are external packages that implement source and/or sink behavior for external services (Jira, Linear, Notion, etc.).

**Directional protocol sketch:**
```elisp
;; Source: fetch content from external service
(plant-connector-fetch connector-id item-id)  ; → fetched content + metadata

;; Sink: send content to external service
(plant-connector-send connector-id content metadata)  ; → result

;; Refresh cached content
(plant-connector-refresh connector-id item-id)
```

**Directional metadata tracking sketch:**
```elisp
(:connector connector-symbol
 :source-name "jira"
 :id "TICKET-123"
 :title "implement feature x"
 :source-details (:url "example.com/ticket-123" :status "todo")
 :cached-location "/path/to/cached/file")
```

Plant would track these references in the store, per-workspace. The connector package is responsible for fetch/send; plant is responsible for the metadata index and cache location management.

**This area requires further design work before implementation.**

### 6. Minor Mode (`plant-mode`)

A minor mode that activates in buffers visiting files inside a plant workspace.

**Activation:** Automatically activates when a buffer's file is within a directory where `plant-workspace-dir` is set (via dir-locals or buffer-local variable).

**Provides:**
- Modeline indicator (e.g., `Plant:feature-auth`)
- Keymap for user-configured plant command bindings (empty by default — see docstring for example)
- Auto-activation via `hack-local-variables-hook` when `plant-workspace-dir` is set

**Does not provide:**
- Its own file browser — delegates to projectile
- Its own major mode — documents are edited in their native major mode (org-mode, markdown-mode, etc.)

### 7. Buffer / Dashboard (`plant-buffer-*`)

A `magit-section`-derived major mode that provides a visual dashboard of all plant workspaces. Entry point: `plant-status`.

**Section hierarchy:**
```
plant-root-section
  └─ plant-workspace-section (value = workspace plist)
       └─ plant-file-section (value = (ws-plist . file-path))
```

**Provides:**
- Collapsible workspace sections with file listings (via `magit-section`)
- Per-section keymaps: workspace sections support `RET` (dired), `d` (delete), `r` (register), `u` (unregister); file sections support `RET` (open)
- Mode-level keys: `g` (refresh), `c` (create), `q` (quit), `?` (transient dispatch)
- Transient dispatch menu via `plant-dispatch` (defined in `plant-transient.el`)
- Refresh cycle: load workspace data from store → erase buffer → render sections → restore point

**Depends on:** Store (workspace data), Workspace (create/register/unregister commands).

**External dependencies:** `magit-section`, `transient`.

## Subsystem Dependencies

```
              ┌──────────────┐
              │    Store     │
              └──────┬───────┘
                     │ (all subsystems may read/write metadata)
         ┌───────────┼───────────┐
         │           │           │
   ┌─────▼──┐  ┌────▼────┐  ┌──▼──────────┐
   │Workspace│  │  Note   │  │  Connector  │
   └────┬────┘  └────┬────┘  │  (future)   │
        │            │       └─────────────┘
        │      ┌─────▼──┐
        │      │ Format  │
        │      └─────────┘
   ┌────▼────┐
   │ Buffer  │ (magit-section, transient)
   └─────────┘
```

- **Store** has no dependencies on other plant subsystems.
- **Format** has no dependencies on other plant subsystems.
- **Workspace** depends on Store (tracking) and Format (file creation).
- **Note** depends on Format (rendering). Optionally aware of Workspace (for defaults) but does not require it.
- **Buffer** depends on Store (workspace data) and Workspace (lifecycle commands). Uses `magit-section` and `transient` (external).
- **Connector** (future) depends on Store (metadata tracking).
- **Minor mode** depends on Workspace (activation context) and Note (keybindings).

External package dependencies: projectile, magit-section, transient.

## Configuration Summary

| Variable | Scope | Default | Purpose |
|---|---|---|---|
| `plant-workspace-content-dir` | Global | `nil` (user must set) | Root for unregistered workspaces |
| `plant-workspace-dir` | Dir-local / buffer-local | `nil` | Active workspace path (relative to project) |
| `plant-format-default` | Global | `"org"` | Default document format |
| `plant-format` | Dir-local / buffer-local | `nil` | Format override |
| `plant-store-directory` | Global | `<user-emacs-directory>/plant/` | Metadata storage location |
| `plant-note-default-keywords` | Global | `(question blocking response todo)` | Built-in note keywords |
