# plant

An Emacs framework for authoring, organizing, and sharing spec documents for coding agents.

The goal of `plant` is to be a central location for humans and AI agents to collaborate on spec documents (or for humans to just draft and store them). Specs are informed by multiple external sources (like Jira/Linear tickets, Notion documents), they live in a `plant` workspace while the user drafts them, and they can be sent to sinks via connectors.

There are several ways of working:
- A user drafts plans that are not associated with code projects — these live in their own `plant` workspace
- A repo manages its own specs in a structured documents directory — the user drafts directly in those
- A user drafts plans in a plant workspace and wants to start work: `plant` allows registering (moving) the workspace into a projectile project so the documents are available to AI agents launched in the project

Some plans are not meant for immediate work but to send elsewhere (Jira tickets, Notion docs, etc.). `plant` allows users to associate outputs with plans via connectors. This repo does not implement the connector layers — those are separate packages.

Although `plant` is standalone, it is part of the `agentsmith` universe and is designed to be compatible with it (no agentsmith-specific code allowed).

Plans also include iterative feedback cycles from AI/human code loops: an agent may write code review to a file, the human responds in the document, feeding it back to an agent. Or the human is reviewing agent code, prepping a doc to share as input.

See [ARCHITECTURE.md](ARCHITECTURE.md) for full design documentation.

## Installation

Requires Emacs 28.1+ and [projectile](https://github.com/bbatsov/projectile).

Add to your load path and require:

```elisp
(require 'plant)
```

This loads all subsystems: store, format backends (org + markdown), workspace, and note.

### Doom Emacs

Add plant to your load path (e.g., clone to `~/.doom.d/local/plant/`) and configure in `config.el`:

```elisp
;; packages.el
(package! plant :recipe (:local-repo "local/plant"))

;; config.el
(after! plant
  ;; Required: Where to store plant content
  (setq plant-workspace-content-dir "~/plant/")
  ;; Required: Subdir to store plant content in registered workspaces
  (setq plant-workspace-dir "plans/")
  ;; Optional: Where plant stores its internal metadata (default: <user-emacs-directory>/plant/)
  ;;; You probably don't want to set this at all
  (setq plant-store-directory (expand-file-name "plant" user-emacs-directory))
  ;; Optional: Default document format: "org" or "markdown" (default: "org")
  (setq plant-format-default "org"))
  
```

Optional keybindings under the plant-mode keymap:

```elisp
(after! plant
  (define-key plant-mode-map (kbd "C-c p n") #'plant-note-insert)
  (define-key plant-mode-map (kbd "C-c p c") #'plant-note-crossref)
  (define-key plant-mode-map (kbd "C-c p C") #'plant-note-crossref-source)
  (define-key plant-mode-map (kbd "C-c p t") #'plant-note-target-set-dwim)
  (define-key plant-mode-map (kbd "C-c p T") #'plant-note-target-new-dwim)
  (define-key plant-mode-map (kbd "C-c p f") #'plant-workspace-find-file)
  (define-key plant-mode-map (kbd "C-c p l") #'plant-workspace-list))
```

or if you prefer something like...

``` elisp
(map! :leader
      (:prefix-map ("a" . "plant")
       :desc "plant status"            "P" #'plant-status

       (:prefix ("p" . "plant")
        :desc "find file"         "f" #'plant-workspace-find-file
        :desc "workspace list"    "p" #'plant-workspace-list

        (:prefix ("n" . "notes")
         :desc "set target"       "t" #'plant-note-target-set-dwim
         :desc "new target"       "n" #'plant-note-target-new-dwim
         :desc "crossref"         "c" #'plant-note-crossref
         :desc "crossref source"  "C" #'plant-note-crossref-source))))
```


## Required Configuration

`plant` does not create directories without explicit user configuration. You **must** set the following before using plant:

```elisp
;; Where your plant workspaces live (required — no default)
(setq plant-workspace-content-dir "~/plant/")
```

### Optional Configuration

```elisp
;; Where plant stores its internal metadata (default: <user-emacs-directory>/plant/)
(setq plant-store-directory (expand-file-name "plant" user-emacs-directory))

;; Default document format: "org" or "markdown" (default: "org")
(setq plant-format-default "org")
```

## Dashboard

Open the plant dashboard with `M-x plant-status`. This shows all workspaces with collapsible file listings, powered by `magit-section`.

### Keybindings

| Key | Context | Description |
|---|---|---|
| `g` | Anywhere | Refresh buffer |
| `c` | Anywhere | Create new workspace |
| `q` | Anywhere | Close buffer |
| `?` | Anywhere | Show dispatch menu |
| `RET` | On workspace | Open workspace in dired |
| `RET` | On file | Open file |
| `d` | On workspace | Delete workspace |
| `r` | On workspace | Register workspace to a project |
| `u` | On workspace | Unregister menu (leave in place or ingest) |
| `i` | Anywhere | Import/adopt existing directory |
| `TAB` | On section | Toggle section collapse |
| `n` / `p` | Anywhere | Move between sections |

## Workspaces

Workspaces are the unit of organization in plant. Each workspace is a directory containing one or more documents.

### Commands

| Command | Description |
|---|---|
| `plant-workspace-create` | Create a new workspace in the content directory |
| `plant-workspace-new-file` | Create a new file in the current workspace and open it |
| `plant-workspace-list` | List all workspaces, jump to one |
| `plant-workspace-find-file` | Find a file within the current workspace |
| `plant-workspace-adopt` | Track an existing directory as a plant workspace |
| `plant-workspace-register` | Move a workspace into a project directory |
| `plant-workspace-unregister` | Stop tracking a workspace (leave files in place) |
| `plant-workspace-ingest` | Move a registered workspace into the content directory |
| `plant-workspace-spin-out` | Promote a subdirectory into its own workspace |

### Registration

Registration moves a workspace from `plant-workspace-content-dir` into a project. You must configure `plant-workspace-dir` globally (or pass the path interactively):

```elisp
;; In your Emacs config — default relative path for registered workspaces
(setq plant-workspace-dir "specs/")
```

Plant moves the workspace into that subdirectory of the target project, writes a `.plant.el` marker for workspace discovery, and updates the store.

### Adopting existing directories

Use `plant-workspace-adopt` to track an existing directory (e.g., a repo's `docs/` folder) as a plant workspace without moving it. The directory stays in place and plant tracks it as a registered workspace.

### Unregistering vs. ingesting

When removing a workspace from plant tracking, there are two options:

- **Unregister** (`plant-workspace-unregister`): Stop tracking the workspace. Files are left where they are. Use this when returning ownership to the original project (e.g., after adopting a repo's docs directory).
- **Ingest** (`plant-workspace-ingest`): Move the workspace files into `plant-workspace-content-dir`. Plant takes full ownership. Use this when you want the workspace available for re-registration to a different project.

In the dashboard (`?` → `u`), a sub-menu offers both options.

## Notes (Structured Annotations)

The note system provides structured annotations with typed keywords and code references. It is independent of the workspace system but uses workspace context when available.

### Commands

| Command | Description |
|---|---|
| `plant-note-insert` | Insert a note with a keyword into the current target |
| `plant-note-crossref` | Insert a crossref (path + line range) from selected region |
| `plant-note-crossref-source` | Insert a crossref with inline source from selected region |
| `plant-note-target-set-dwim` | Set note target file (project if available, else buffer) |
| `plant-note-target-set-for-project` | Set note target file for the current project |
| `plant-note-target-set-for-buffer` | Set note target file for the current buffer |
| `plant-note-target-new-dwim` | Create a new note target file and set it as active |

### Workflow

1. Set a target: `M-x plant-note-target-set-dwim` (pick an existing file) or `M-x plant-note-target-new-dwim` (create one)
2. Navigate to code you want to reference
3. Select a region and run `M-x plant-note-crossref` or `M-x plant-note-crossref-source`
4. Add typed feedback with `M-x plant-note-insert` (prompts for keyword like QUESTION, BLOCKING, etc.)

### Target Resolution

1. Buffer-local target (set via `plant-note-target-set-for-buffer`)
2. Project-local target (set via `plant-note-target-set-for-project`)

### Keywords

Built-in keywords: `QUESTION`, `BLOCKING`, `RESPONSE`, `TODO`.

Register custom keywords:

```elisp
(plant-note-keyword-register
 :name "approved"
 :keyword "APPROVED")

;; Subsection keywords nest under the previous entry
(plant-note-keyword-register
 :name "response"
 :keyword "RESPONSE"
 :subsection t)
```

## Format Backends

Plant uses swappable format backends for document creation and annotation rendering. Two backends ship by default: `org` and `markdown`.

### Per-project format override

Set `plant-format` in your project's `.dir-locals.el` to override the global default:

```elisp
;; .dir-locals.el
((nil . ((plant-format . "markdown"))))
```

Resolution order: dir-locals `plant-format` > `plant-format-default`.

### Writing a custom format backend

Register a backend with `plant-format-register`. All five handler keys are required:

```elisp
(require 'plant-format)

(plant-format-register 'rst
  :create-file     #'my-rst-create-file     ;; (fn name dir) → file-path
  :note-insert     #'my-rst-note-insert     ;; (fn note target-buffer)
  :crossref        #'my-rst-crossref        ;; (fn file-path start-line end-line) → string
  :crossref-source #'my-rst-crossref-source ;; (fn file-path start-line end-line source-text) → string
  :keyword-format  #'my-rst-keyword-format) ;; (fn keyword-plist) → string
```

To override a single handler of an existing backend:

```elisp
(plant-format-override 'org :crossref #'my-custom-org-crossref)
```

## Minor Mode (`plant-mode`)

`plant-mode` is a minor mode that auto-activates in buffers under a directory with a `.plant.el` ancestor. It provides an empty keymap (`plant-mode-map`) for user-defined bindings.


### Example keybindings

```elisp
(define-key plant-mode-map (kbd "C-c p n") #'plant-note-insert)
(define-key plant-mode-map (kbd "C-c p c") #'plant-note-crossref)
(define-key plant-mode-map (kbd "C-c p C") #'plant-note-crossref-source)
(define-key plant-mode-map (kbd "C-c p t") #'plant-note-target-set-dwim)
(define-key plant-mode-map (kbd "C-c p T") #'plant-note-target-new-dwim)
(define-key plant-mode-map (kbd "C-c p f") #'plant-workspace-find-file)
(define-key plant-mode-map (kbd "C-c p l") #'plant-workspace-list)
```

## Configuration Reference

| Variable | Scope | Default | Description |
|---|---|---|---|
| `plant-workspace-content-dir` | Global | `nil` (required) | Root directory for unregistered workspaces |
| `plant-workspace-dir` | Global | `nil` (required) | Default relative path for workspace registration |
| `plant-format-default` | Global | `"org"` | Default document format |
| `plant-format` | Dir-local | `nil` | Per-project format override |
| `plant-store-directory` | Global | `<user-emacs-directory>/plant/` | Metadata storage location |
| `plant-note-default-keywords` | Global | `(question blocking response todo)` | Built-in keyword list |

## Running Tests

```bash
emacs -batch -L . -L test/ -l ert -l plant-store-test -f ert-run-tests-batch-and-exit
emacs -batch -L . -L test/ -l ert -l plant-format-test -f ert-run-tests-batch-and-exit
emacs -batch -L . -L test/ -l ert -l plant-workspace-test -f ert-run-tests-batch-and-exit
emacs -batch -L . -L test/ -l ert -l plant-note-test -f ert-run-tests-batch-and-exit
emacs -batch -L . -L test/ -l ert -l plant-test -f ert-run-tests-batch-and-exit
```
