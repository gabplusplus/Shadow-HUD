# Security

## Reporting a problem

Please do not open a public issue for a security problem. Use
[Report a vulnerability](https://github.com/gabplusplus/Shadow-HUD/security/advisories/new) instead: only the owner of this project sees it.
Say what you found, how to repeat it, and which version you use. This is a hobby project, so an answer can take a while.

Fixes go into the newest release only.

## Is this the real Shadow HUD?

- The only official downloads are on this repository's [Releases page](https://github.com/gabplusplus/Shadow-HUD/releases). The notes of a
  release give the SHA-256 of its download; compare it with `shasum -a 256 <file>`.
- **There is no official ready-made firmware.** Do not install a "Shadow HUD firmware" that someone else gives you. Build the patch yourself, as
  the [README](README.md#setting-it-up) explains, and use `screenfw` from this repository: it refuses every file but the two it knows.
