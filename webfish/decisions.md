# Decisions

Newest first. One line each, with who decided and when.

| Date | Decision | Decided by |
|---|---|---|
| 2026-12-12 | **No FluffyChat promotion in the app** (post-update dialog, donation links, FluffyChat links, pictures, name): removed in the overlay and guarded by `webfish/check-branding.sh`; the licence notice and an attribution to FluffyChat stay in About. | Requested by the operator session after the owner saw the dialog on iPhone; not decided until the owner merges |
| 2026-12-02 | **Where the app's source lives (plan decision D4):** the public repository `ctx-systems/chat-app`. It is a normal repository, not a GitHub fork; `main` carries FluffyChat's full history, and FluffyChat is tracked as the remote `upstream`. The server side stays private. | Marinus (owner); relayed to the agent through the operator session |
| 2026-12-02 | **App base (plan decision D3):** FluffyChat, at release v2.11.6. | Recommendation in the plan; the owner's brief asked for it |
