# Upgrade notes

What an operator has to do or decide when upgrading, newest first. The
release notes on GitHub list every change; this file covers the actions:
renamed or removed values, settings that now fail to render or start, and
defaults that change behaviour.

A section is headed with the version that ships it (`## 0.2.0 — <title>`).
A pull request that adds notes heads them `## Next — <title>`; the release
renames each `Next` to its version. A renamed value gets a row in an
old-to-new table and keeps working, deprecated, until a later release removes
it.
