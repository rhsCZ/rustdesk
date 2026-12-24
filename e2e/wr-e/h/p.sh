#!/bin/bash
# The harness was written for podman; on the runner this maps its calls to docker.
a=()
case "$1 $2" in
"network exists") docker network inspect "$3" > /dev/null 2>&1; exit $?;;
esac
if [ "$1" = rm ]; then
  shift; ids=()
  for x in "$@"; do case "$x" in -f|-i|-t|0) ;; *) ids+=("$x");; esac; done
  [ ${#ids[@]} -eq 0 ] && exit 0
  docker rm -f "${ids[@]}"; exit 0
fi
for x in "$@"; do
  case "$x" in
  --cap-add=*,*) IFS=, read -ra caps <<< "${x#--cap-add=}"; for c in "${caps[@]}"; do a+=("--cap-add=$c"); done;;
  *) a+=("$x");;
  esac
done
exec docker "${a[@]}"
