an emacs major mode for generating spec documents for coding agents

the goal of `plant` is to be a central location for humans and ai agents to collaborate on spec documents (or for humans to just draft and store them). Specs are informed by multiple external sources (like jira/linear tickets, notion documents), they live in a `plant` workspace while the user drafts it (specs can be one or more documents), and they can be SENT to sinks. There are two ways of working:
 - a user is drafting plans that are not associated with code projects, these may live in their own `plant` workspace
 - a repo manages its own specs in some kind of structured documents directory, the user is drafting directly in those
 - a user has drafted plans in a plant workspace and wants to start work on them: `plant` allows moving the workspace directly into a projectile project so the documents are available to ai agents launched in the project
   - in this way, plans can be registered with projects (`plant` tracks which projects are registered so users can see where things are checked out)

Some plans the goal is NOT to immediately start work from them but to send them elsewhere, jira tickets, notion docs, etc. `plant` allows users to associate outputs with plans. 
 - in this way, humans can share information from `plant` with external services that others collaborate on. because we have connectors to those services, they can then be used as inputs to further refine local plans & send them off.
 
This repo does not implement the connector layers, those are separate packages.

Although `plant` is standalone, it is part of the `agentsmith` universe, and is designed to be compatible with it (no agentsmith specific code allowed!), where agentsmith workspaces represent common targets for `plant` workspaces to be registered.
  
## project management layer
  - plant integrates with `projectile` to track documents associated with projects
### files that can be tracked are:
   - documentation (docs), these are files that live in a repo or subdirectory of a repo that contain documentation of different components.
   - plans 
     - these are organized by `plant` in a plant workspace, users may have multiple workspaces that organize plans
     - these are organized OUTSIDE of the repository, they can later be ASSIGNED to a repository. 
       - plant keeps track of repo assignment - plans may be assigned to multiple projects
       - when plans are assigned to a project, `plant` tracks them in an alist (or whatever the best structure is--propose one)
     - `plant` workspaces 
     
     

## Human communication & feedback layer
#### Project methods
#### Code Review
 - ability to activate a buffer or document as the default location for review comments to go for the project
    - `plant-review-feedback-file-select` - opens file picker, choose dest
    - `plant-review-feedback-file-new` - opens file creation, choose dest 
    - `plant-review-feedback-buffer-set-for-project` - set buffer as the destination for the project
    - `plant-review-feedback-buffer-set-for-buffer` - set buffer as the destination for the buffer
 - ability to select a block of code & reference it in the code review file (by file path relative to the repo root, not global file path), line number references. 
   - two helpers: 
    - one to send just the path + line number range
    - one to send the path + line number range + a source block copy of it so the reviewer can edit it to provide nuanced feedback


# Architecture
`plant` architcture is modular with swappable backends. it is designed for extensibility. Typically, users set up a default backend for each subsystem and roll with it. But backends are configurable at the workspace, project, buffer level where appropriate.

### Workspaces

### Connectors
`plant` connectors are implemented as separate emacs packages, they are out of scope for this repo.

`plant` itself DOES implement a metadata tracking method that allows users to track the items that are inputs and outputs via connectors. something like:

``` 
(:connector connector-name
 :source-name "jira"
 :id "ticket-123"
 :title "implement feature x"
 :source-details (:url "example.com/ticket-123" :status "todo")
 :cached-location 'path-to-file'
)
```
where `source-details` is kind of backend dependent, but a consistent set of top level details across backends allows plant to display the info in a list. The connector is responsible for fetching the content and caching it in the plant workspace so the user can referr to the content from emacs. each connector implements a refresh method to refetch the content, `plant` calls the generic refresh method that gets dispatched to the backend, etc.

### Code review
- Templates for each auto-insert comment type, etc.
- backend impl is a collection of these templates
  - users may override individual templates in default backends, or write their own
- org mode backend default
- also ships with markdown backend

