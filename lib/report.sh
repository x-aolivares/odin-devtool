list_state() {
  info "Estado de dependencias (ODIN_HOME=$ODIN_HOME)"
  local f cap ver path count who
  local any=0
  for f in "$STATE_DIR"/*.state; do
    [ -f "$f" ] || continue
    any=1
    cap="$(basename "$f" .state)"
    ver="$(reg_get_field "$cap" version)"
    path="$(reg_get_field "$cap" path)"
    count="$(reg_consumer_count "$cap")"
    who="$(reg_list_consumers "$cap" | tr '\n' ',' | sed 's/,$//')"
    printf '  - %-16s version=%-10s consumers=%s path=%s\n' "$cap" "${ver:-?}" "${who:-none}" "${path:-?}"
  done
  [ "$any" -eq 1 ] || echo "  (sin registros)"
}
