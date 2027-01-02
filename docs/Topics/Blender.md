# Blender

Rules for work on a Blender scene. Import this page only in a project with a scene.

## Commit each version of a scene

Commit each version of a scene before you change it. A version is a state that you rendered
and looked at.

- Commit the source of the scene. That is the script that builds it, or the `.blend` file when
  no script does.
- Commit the renders that the project keeps in the same commit as their source.
- Commit a rejected version too. The user can ask to go back to it.
- Do this in each working agreement mode. The rule gives no leave to push or to merge.

The fault that taught it: a session changed a scene in place between two drafts. The earlier
look then had no commit to return to.
