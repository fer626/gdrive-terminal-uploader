# 🚀 TuxUp - Google Drive Uploader

Sube archivos y carpetas a Google Drive desde la terminal, compatible con Termux (Android).

## Instalación rápida
```bash
bash <(curl -s https://raw.githubusercontent.com/TU-USUARIO/tuxup/main/tuxup.sh) archivo.txt
```

## Características

- ✅ Autenticación 100% desde terminal (sin navegador)
- ✅ Compatible con Termux (Android)
- ✅ Comprime archivos automáticamente
- ✅ Elimina carpetas .git antes de subir
- ✅ Crea carpeta "tuxup" automáticamente en Drive

## Uso
```bash
# Primera vez: se solicitará autenticación
bash <(curl -s https://raw.githubusercontent.com/TU-USUARIO/tuxup/main/tuxup.sh) documento.pdf

# Subir carpeta
bash <(curl -s https://raw.githubusercontent.com/TU-USUARIO/tuxup/main/tuxup.sh) mi_proyecto/
```

## Dependencias
```bash
# En Termux
pkg install curl jq tar openssl

# En Linux
sudo apt install curl jq tar openssl
```
