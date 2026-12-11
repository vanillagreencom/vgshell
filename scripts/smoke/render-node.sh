# Sourced by scripts/smoke/harness.sh and scripts/qml-unit.sh: the one
# reading of whether this run can draw on a GPU. A confined lane sees no
# /dev/dri, and a run there must start no compositor, Xvfb or GL.
#
# read_render_node sets render_node to the first character device among
# /dev/dri/renderD*, or to empty where none is visible.
read_render_node() {
  local candidate
  render_node=""
  for candidate in /dev/dri/renderD*; do
    [[ -c $candidate ]] && { render_node="$candidate"; return 0; }
  done
  return 0
}
