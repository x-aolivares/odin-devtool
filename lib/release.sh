# --- Release (desregistrar + GC) -----------------------------------------
release_service() {
  local service="$1"
  info "Liberando consumidor '$service' ..."
  local f cap count
  local -a removed=() kept=() gc_failed=()

  # 1) desmarcar de inmediato en todas las deps
  for f in "$STATE_DIR"/*.state; do
    [ -f "$f" ] || continue
    cap="$(basename "$f" .state)"
    if reg_list_consumers "$cap" | grep -qFx "$service"; then
      reg_remove_consumer "$cap" "$service"
      info "[$cap] consumidor '$service' desregistrado"
    fi
  done

  # 2) garbage-collect deps sin consumidores
  for f in "$STATE_DIR"/*.state; do
    [ -f "$f" ] || continue
    cap="$(basename "$f" .state)"
    count="$(reg_consumer_count "$cap")"
    if [ "${count:-0}" -eq 0 ]; then
      local path; path="$(reg_get_field "$cap" path)"
      # Layout versionado: borrar la raíz completa (todas las versiones),
      # nunca una carpeta <versión> suelta.
      if [ -n "$path" ] && [ -e "$path" ]; then
        info "[$cap] sin consumidores -> eliminando $path"
        if rm -rf "$path"; then
          rm -f "$f"
          clear_local_pin "$cap"
          removed+=("$cap")
          success "[$cap] eliminado"
        else
          gc_failed+=("$cap")
          warn "[$cap] sin consumidores pero no se pudo borrar $path (se reintentará en próxima corrida)"
        fi
      else
        rm -f "$f"
        clear_local_pin "$cap"
        removed+=("$cap")
      fi
    else
      local who; who="$(reg_list_consumers "$cap" | tr '\n' ',' | sed 's/,$//')"
      kept+=("$cap(usado por: $who)")
    fi
  done

  echo
  info "Resumen release '$service':"
  echo "  eliminadas: ${removed[*]:-ninguna}"
  echo "  conservadas: ${kept[*]:-ninguna}"
  echo "  fallos GC: ${gc_failed[*]:-ninguno}"
  [ "${#gc_failed[@]}" -eq 0 ]
}
