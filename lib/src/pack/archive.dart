// note: archive 4.7.1 symlink handling — TarEncoder stores a symlink as a
// symbolic-link tar entry (typeFlag symbolicLink): the target string goes into
// the header's linkname field and no content body is written. It does NOT
// flatten/follow the symlink to the target's bytes, so extraction recreates a
// symlink pointing at the stored target. This matches the repo's copy.dart
// rule that symlinks are recreated, never traversed.
library;
