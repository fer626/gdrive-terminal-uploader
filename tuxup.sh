#!/bin/bash

# TuxUp - Subir archivos y carpetas a Google Drive
# Uso: bash <(curl -s https://raw.githubusercontent.com/usuario/repo/main/tuxup.sh) <archivo_o_carpeta>
# Compatible con Termux (Android)

set -e

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Detectar si estamos en Termux
IS_TERMUX=false
if [ -d "/data/data/com.termux" ]; then
    IS_TERMUX=true
fi

# Configurar directorio de configuración
if [ "$IS_TERMUX" = true ]; then
    CONFIG_DIR="$HOME/.config/tuxup"
else
    CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/tuxup"
fi

CONFIG_FILE="$CONFIG_DIR/credentials.json"

# Función para imprimir mensajes
log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

log_step() {
    echo -e "${BLUE}[PASO]${NC} $1"
}

# Verificar dependencias
check_dependencies() {
    local missing_deps=()
    
    for cmd in curl jq tar; do
        if ! command -v $cmd &> /dev/null; then
            missing_deps+=($cmd)
        fi
    done
    
    if [ ${#missing_deps[@]} -gt 0 ]; then
        log_error "Dependencias faltantes: ${missing_deps[*]}"
        if [ "$IS_TERMUX" = true ]; then
            log_info "Instala con: pkg install ${missing_deps[*]}"
        else
            log_info "Instala con: sudo apt install ${missing_deps[*]} (Debian/Ubuntu)"
        fi
        exit 1
    fi
}

# Función para autenticación inicial (Device Flow)
authenticate_device_flow() {
    log_step "Iniciando autenticación con Google Drive..."
    
    # Client ID público para aplicaciones nativas (puedes usar el tuyo propio)
    local CLIENT_ID="YOUR_CLIENT_ID.apps.googleusercontent.com"
    local CLIENT_SECRET="YOUR_CLIENT_SECRET"
    
    log_info "Solicitando código de dispositivo..."
    
    # Solicitar código de dispositivo
    local device_response=$(curl -s -X POST https://oauth2.googleapis.com/device/code \
        -d "client_id=$CLIENT_ID" \
        -d "scope=https://www.googleapis.com/auth/drive.file")
    
    local device_code=$(echo "$device_response" | jq -r '.device_code')
    local user_code=$(echo "$device_response" | jq -r '.user_code')
    local verification_url=$(echo "$device_response" | jq -r '.verification_url')
    local interval=$(echo "$device_response" | jq -r '.interval // 5')
    
    if [ "$device_code" = "null" ]; then
        log_error "Error al obtener código de dispositivo"
        echo "$device_response"
        exit 1
    fi
    
    echo ""
    echo "╔═══════════════════════════════════════════════════════════╗"
    echo "║           AUTENTICACIÓN DE GOOGLE DRIVE                   ║"
    echo "╚═══════════════════════════════════════════════════════════╝"
    echo ""
    echo "  1. Abre este enlace en tu navegador (puedes usar otro dispositivo):"
    echo "     ${BLUE}$verification_url${NC}"
    echo ""
    echo "  2. Ingresa este código:"
    echo "     ${GREEN}$user_code${NC}"
    echo ""
    echo "  Esperando autorización..."
    echo ""
    
    # Polling para obtener tokens
    local access_token=""
    local refresh_token=""
    local max_attempts=60
    local attempts=0
    
    while [ $attempts -lt $max_attempts ]; do
        sleep $interval
        
        local token_response=$(curl -s -X POST https://oauth2.googleapis.com/token \
            -d "client_id=$CLIENT_ID" \
            -d "client_secret=$CLIENT_SECRET" \
            -d "device_code=$device_code" \
            -d "grant_type=urn:ietf:params:oauth:grant-type:device_code")
        
        access_token=$(echo "$token_response" | jq -r '.access_token // empty')
        
        if [ -n "$access_token" ]; then
            refresh_token=$(echo "$token_response" | jq -r '.refresh_token')
            log_info "¡Autenticación exitosa!"
            
            # Guardar credenciales
            mkdir -p "$CONFIG_DIR"
            cat > "$CONFIG_FILE" <<EOF
{
    "client_id": "$CLIENT_ID",
    "client_secret": "$CLIENT_SECRET",
    "refresh_token": "$refresh_token"
}
EOF
            chmod 600 "$CONFIG_FILE"
            log_info "Credenciales guardadas en: $CONFIG_FILE"
            return 0
        fi
        
        local error=$(echo "$token_response" | jq -r '.error // empty')
        if [ "$error" != "authorization_pending" ] && [ -n "$error" ]; then
            log_error "Error en autenticación: $error"
            exit 1
        fi
        
        attempts=$((attempts + 1))
        echo -n "."
    done
    
    log_error "Tiempo de espera agotado. Por favor intenta de nuevo."
    exit 1
}

# Función alternativa: Autenticación con Service Account
authenticate_service_account() {
    log_step "Configurando Service Account..."
    
    echo "Pega el contenido del archivo JSON de tu Service Account y presiona Enter dos veces:"
    
    local json_content=""
    local line=""
    local empty_lines=0
    
    while IFS= read -r line; do
        if [ -z "$line" ]; then
            empty_lines=$((empty_lines + 1))
            if [ $empty_lines -ge 2 ]; then
                break
            fi
        else
            empty_lines=0
            json_content="${json_content}${line}"
        fi
    done
    
    if [ -z "$json_content" ]; then
        log_error "No se proporcionó contenido JSON"
        exit 1
    fi
    
    # Guardar credenciales
    mkdir -p "$CONFIG_DIR"
    echo "$json_content" > "$CONFIG_FILE"
    chmod 600 "$CONFIG_FILE"
    
    log_info "Credenciales de Service Account guardadas"
}

# Cargar credenciales
load_credentials() {
    if [ ! -f "$CONFIG_FILE" ]; then
        return 1
    fi
    
    if grep -q "private_key" "$CONFIG_FILE" 2>/dev/null; then
        # Es Service Account
        echo "service_account"
    else
        # Es OAuth
        echo "oauth"
    fi
}

# Función para obtener access token (OAuth)
get_access_token_oauth() {
    local client_id=$(jq -r '.client_id' "$CONFIG_FILE")
    local client_secret=$(jq -r '.client_secret' "$CONFIG_FILE")
    local refresh_token=$(jq -r '.refresh_token' "$CONFIG_FILE")
    
    local response=$(curl -s -X POST https://oauth2.googleapis.com/token \
        -d "client_id=$client_id" \
        -d "client_secret=$client_secret" \
        -d "refresh_token=$refresh_token" \
        -d "grant_type=refresh_token")
    
    local access_token=$(echo "$response" | jq -r '.access_token // empty')
    
    if [ -z "$access_token" ]; then
        log_error "No se pudo obtener el access token"
        echo "$response"
        exit 1
    fi
    
    echo "$access_token"
}

# Función para obtener access token (Service Account)
get_access_token_service_account() {
    local private_key=$(jq -r '.private_key' "$CONFIG_FILE")
    local client_email=$(jq -r '.client_email' "$CONFIG_FILE")
    
    local now=$(date +%s)
    local exp=$((now + 3600))
    
    # Crear JWT Header
    local header='{"alg":"RS256","typ":"JWT"}'
    local header_b64=$(echo -n "$header" | base64 -w 0 | tr '+/' '-_' | tr -d '=')
    
    # Crear JWT Payload
    local payload=$(cat <<EOF
{
    "iss": "$client_email",
    "scope": "https://www.googleapis.com/auth/drive.file",
    "aud": "https://oauth2.googleapis.com/token",
    "exp": $exp,
    "iat": $now
}
EOF
)
    local payload_b64=$(echo -n "$payload" | base64 -w 0 | tr '+/' '-_' | tr -d '=')
    
    # Firmar JWT
    local jwt_unsigned="${header_b64}.${payload_b64}"
    local signature=$(echo -n "$jwt_unsigned" | openssl dgst -sha256 -sign <(echo "$private_key") | base64 -w 0 | tr '+/' '-_' | tr -d '=')
    
    local jwt="${jwt_unsigned}.${signature}"
    
    # Obtener access token
    local response=$(curl -s -X POST https://oauth2.googleapis.com/token \
        -d "grant_type=urn:ietf:params:oauth:jwt-bearer" \
        -d "assertion=$jwt")
    
    local access_token=$(echo "$response" | jq -r '.access_token // empty')
    
    if [ -z "$access_token" ]; then
        log_error "No se pudo obtener el access token"
        echo "$response"
        exit 1
    fi
    
    echo "$access_token"
}

# Función para buscar o crear carpeta en Drive
get_or_create_folder() {
    local folder_name="$1"
    local access_token="$2"
    
    # Buscar carpeta existente
    local search_response=$(curl -s -X GET \
        "https://www.googleapis.com/drive/v3/files?q=name='$folder_name'+and+mimeType='application/vnd.google-apps.folder'+and+trashed=false" \
        -H "Authorization: Bearer $access_token")
    
    local folder_id=$(echo "$search_response" | jq -r '.files[0].id // empty')
    
    if [ -n "$folder_id" ]; then
        log_info "Carpeta '$folder_name' encontrada"
        echo "$folder_id"
        return
    fi
    
    # Crear carpeta si no existe
    log_info "Creando carpeta '$folder_name'..."
    local create_response=$(curl -s -X POST \
        "https://www.googleapis.com/drive/v3/files" \
        -H "Authorization: Bearer $access_token" \
        -H "Content-Type: application/json" \
        -d "{\"name\": \"$folder_name\", \"mimeType\": \"application/vnd.google-apps.folder\"}")
    
    folder_id=$(echo "$create_response" | jq -r '.id // empty')
    
    if [ -z "$folder_id" ]; then
        log_error "No se pudo crear la carpeta"
        echo "$create_response"
        exit 1
    fi
    
    log_info "Carpeta creada"
    echo "$folder_id"
}

# Función para subir archivo a Drive
upload_file() {
    local file_path="$1"
    local folder_id="$2"
    local access_token="$3"
    local filename=$(basename "$file_path")
    
    log_info "Subiendo '$filename'..."
    
    local boundary="tuxup_boundary_$(date +%s)"
    local metadata="{\"name\": \"$filename\", \"parents\": [\"$folder_id\"]}"
    
    local response=$(curl -s -X POST \
        "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart" \
        -H "Authorization: Bearer $access_token" \
        -H "Content-Type: multipart/related; boundary=$boundary" \
        --data-binary @- <<EOF
--$boundary
Content-Type: application/json; charset=UTF-8

$metadata
--$boundary
Content-Type: application/gzip

$(cat "$file_path")
--$boundary--
EOF
)
    
    local file_id=$(echo "$response" | jq -r '.id // empty')
    
    if [ -z "$file_id" ]; then
        log_error "Error al subir el archivo"
        echo "$response"
        exit 1
    fi
    
    log_info "¡Archivo subido exitosamente!"
}

# Función para comprimir
compress_target() {
    local target="$1"
    local timestamp=$(date +%Y%m%d_%H%M%S)
    local basename=$(basename "$target")
    local compressed_file="/tmp/${basename}_${timestamp}.tar.gz"
    
    log_info "Comprimiendo..."
    
    tar -czf "$compressed_file" -C "$(dirname "$target")" "$(basename "$target")" 2>/dev/null
    
    echo "$compressed_file"
}

# Programa principal
main() {
    # Verificar dependencias
    check_dependencies
    
    # Verificar argumento
    if [ $# -eq 0 ]; then
        log_error "Uso: $0 <archivo_o_carpeta>"
        exit 1
    fi
    
    TARGET="$1"
    
    # Verificar que existe
    if [ ! -e "$TARGET" ]; then
        log_error "No existe: $TARGET"
        exit 1
    fi
    
    # Verificar autenticación
    AUTH_TYPE=$(load_credentials)
    
    if [ -z "$AUTH_TYPE" ]; then
        log_warning "No hay credenciales configuradas"
        echo ""
        echo "Selecciona método de autenticación:"
        echo "  1) Device Flow (recomendado para terminal)"
        echo "  2) Service Account (para uso automatizado)"
        read -p "Opción [1]: " auth_choice
        auth_choice=${auth_choice:-1}
        
        case $auth_choice in
            1) authenticate_device_flow ;;
            2) authenticate_service_account ;;
            *) log_error "Opción inválida"; exit 1 ;;
        esac
        
        AUTH_TYPE=$(load_credentials)
    fi
    
    # Obtener access token
    log_info "Obteniendo token de acceso..."
    if [ "$AUTH_TYPE" = "oauth" ]; then
        ACCESS_TOKEN=$(get_access_token_oauth)
    else
        ACCESS_TOKEN=$(get_access_token_service_account)
    fi
    
    # Obtener carpeta tuxup
    FOLDER_ID=$(get_or_create_folder "tuxup" "$ACCESS_TOKEN")
    
    # Procesar archivo o carpeta
    if [ -f "$TARGET" ]; then
        log_info "Procesando archivo..."
        COMPRESSED=$(compress_target "$TARGET")
    elif [ -d "$TARGET" ]; then
        log_info "Procesando carpeta..."
        
        # Eliminar .git
        if [ -d "$TARGET/.git" ]; then
            log_warning "Eliminando .git..."
            rm -rf "$TARGET/.git"
        fi
        
        # Clonar contenido
        PARENT=$(dirname "$TARGET")
        BASENAME=$(basename "$TARGET")
        CLONE_DIR="$PARENT/${BASENAME}_clone_$(date +%s)"
        
        log_info "Clonando contenido..."
        mkdir -p "$CLONE_DIR"
        
        # Usar cp en lugar de rsync para compatibilidad con Termux
        cp -r "$TARGET"/* "$CLONE_DIR"/ 2>/dev/null || true
        
        COMPRESSED=$(compress_target "$CLONE_DIR")
        rm -rf "$CLONE_DIR"
    fi
    
    # Subir a Drive
    upload_file "$COMPRESSED" "$FOLDER_ID" "$ACCESS_TOKEN"
    
    # Limpiar
    rm -f "$COMPRESSED"
    
    log_info "✓ Proceso completado"
}

# Ejecutar
main "$@"
