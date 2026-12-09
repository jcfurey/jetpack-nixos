# Sourced in a writable kernel tree by the kernel and SDK builders.
# Keep the exact same patch ordering and reference config source.
patches=("$nanoPatches"/0*.patch)
[[ ${#patches[@]} -eq 27 ]]
for patch in "${patches[@]}"; do
  git apply --whitespace=nowarn "$patch"
done
: > .scmversion
# Host build tools generated from this source must use the *current* build
# architecture's interpreters, not paths from a prior kernel build.
patchShebangs --build scripts
