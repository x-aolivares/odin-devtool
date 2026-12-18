# --- Ensure (modular, per-dep) --------------------------------------------
ensure_one() {
  local cap="$1" service="$2"
  local version path
  version="$(cap_version "$cap")"
  path="$(cap_path "$cap")"

  info "[$cap] asegurando (version objetivo: $version) para servicio '$service' ..."
  # Antes de tocar nada: si ya hay una instalación del sistema para esta
  # dependencia, respaldarla para poder rehabilitarla al desinstalar Odín.
  backup_external_install "$cap" || true
  if cap_ensure "$cap"; then
    # La versión asegurada queda instalada y activa (lado a lado en disco).
    if cap_is_versioned "$cap"; then
      cap_mark_version_installed "$cap" "$version" 1
    fi
    # upsert consumer only on success
    if reg_add_consumer "$cap" "$service" "$version" "$path"; then
      success "[$cap] OK (registrado: $service)"
      return 0
    else
      error "[$cap] instalado pero falló el registro de consumidor"
      return 1
    fi
  else
    error "[$cap] FALLÓ (servicio '$service' NO registrado para esta capacidad)"
    return 1
  fi
}
