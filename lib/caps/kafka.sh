# --- Capability: kafka (server+ui artifacts) ------------------------------
cap_version_kafka() { echo "$KAFKA_VERSION"; }
cap_path_kafka()    { echo "$TOOLS_DIR/kafka"; }

ensure_kafka() {
  local base; base="$(cap_path_kafka)"
  cap_migrate_legacy_layout kafka ""
  local dest; dest="$(cap_version_dir kafka "$KAFKA_VERSION")"
  local kafka_core="$dest/kafka-core" kafka_ui="$dest/kafka-ui"
  mkdir -p "$kafka_core" "$kafka_ui"
  local tgz="kafka_${SCALA_VERSION}-${KAFKA_VERSION}.tgz"
  local url="https://dlcdn.apache.org/kafka/${KAFKA_VERSION}/${tgz}"
  if [ ! -d "$kafka_core/bin" ]; then
    info "Instalando Kafka ${KAFKA_VERSION} ..."
    local tmp="$dest/$tgz"
    download "$url" "$tmp" || { error "Falló descarga de Kafka"; return 1; }
    tar -xzf "$tmp" -C "$dest"
    local extracted="$dest/kafka_${SCALA_VERSION}-${KAFKA_VERSION}"
    if [ -d "$extracted" ]; then rm -rf "$kafka_core"; mv "$extracted" "$kafka_core"; fi
    rm -f "$tmp"
    mkdir -p "$kafka_core/config/kraft"
    if [ -f "$kafka_core/config/server.properties" ] && [ ! -f "$kafka_core/config/kraft/server.properties" ]; then
      cp "$kafka_core/config/server.properties" "$kafka_core/config/kraft/server.properties"
    fi
    success "Kafka ${KAFKA_VERSION} instalado"
  else
    success "Kafka ya presente ($kafka_core)"
  fi
  if [ ! -f "$kafka_ui/main.jar" ]; then
    info "Instalando Kafdrop UI ${KAFDROP_VERSION} ..."
    download "https://github.com/obsidiandynamics/kafdrop/releases/download/${KAFDROP_VERSION}/kafdrop-${KAFDROP_VERSION}.jar" "$kafka_ui/main.jar" \
      || { error "Falló descarga de Kafdrop"; return 1; }
    success "Kafdrop UI ${KAFDROP_VERSION} instalado"
  else
    success "Kafdrop UI ya presente"
  fi
  cap_mark_version_installed kafka "$KAFKA_VERSION" 1
}
