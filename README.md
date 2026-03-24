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
(require 'plant-store)
(require 'plant-format)
(require 'plant-format-org)       ;; org-mode format backend
(require 'plant-format-markdown)  ;; markdown format backend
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

## Running Tests

```bash
emacs -batch -L . -L test/ -l ert -l plant-store-test -f ert-run-tests-batch-and-exit
emacs -batch -L . -L test/ -l ert -l plant-format-test -f ert-run-tests-batch-and-exit
emacs -batch -L . -L test/ -l ert -l plant-workspace-test -f ert-run-tests-batch-and-exit
```
