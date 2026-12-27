#!/usr/bin/env bash
# Fungsi menu alias untuk run.sh.

alias_domain() {
    local domain
    printf 'Nama domain (contoh: php5.local): ' >&2
    read -r domain || return 1
    domain=$(printf '%s' "$domain" | tr '[:upper:]' '[:lower:]')
    if [[ ${#domain} -gt 253 || ! "$domain" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]([a-z0-9-]{0,61}[a-z0-9])?$ ]]; then
        echo '[ERROR] Nama domain tidak valid.' >&2
        return 1
    fi
    printf '%s\n' "$domain"
}

alias_render() {
    local domain="$1" ver="$2"
    awk -v port="${WEB_PORT[$ver]}" -v name="$domain" -v version="$ver" '
        /^    server \{/ { block = $0; capture = 1; selected = 0; next }
        capture && $1 == "listen" && $2 == port ";" {
            $0 = "        listen 8080;\n        allow 127.0.0.1;\n        allow ::1;\n        deny all;"
            selected = 1
        }
        capture && $1 == "server_name" { $0 = "        server_name " name ";" }
        /^    }([[:space:]]*#.*)?$/ && capture {
            block = block "\n    }"
            if (selected) { print "# PHP " version "\n" block; found = 1; exit }
            capture = 0
        }
        capture { block = block "\n" $0 }
        END { if (!found) exit 1 }
    ' "$ROOT/conf/nginx/nginx.conf"
}

alias_nginx() {
    "$(brew_prefix)/opt/nginx/bin/nginx" -p "$ROOT/" -c "$ROOT/conf/nginx/nginx.conf" "$@"
}

alias_apply() (
    local domain="$1" ver="${2:-}" dir="$ROOT/conf/nginx/aliases"
    local file="$dir/$domain.conf" staging mapping
    local marker='# mydevenv-mac alias'
    if ! grep -qF 'include aliases/*.conf;' "$ROOT/conf/nginx/nginx.conf"; then
        echo '[ERROR] Konfigurasi alias belum aktif. Jalankan menu [7] terlebih dahulu.'
        return 1
    fi
    mkdir -p "$dir" || return 1
    if [ -z "$ver" ] && [ ! -f "$file" ]; then
        echo "[ERROR] Alias $domain tidak ditemukan."
        return 1
    fi
    staging=$(mktemp -d "$dir/.change.XXXXXXXX") || return 1
    trap 'rm -f -- "$staging/new" "$staging/previous"; rmdir "$staging"' EXIT
    if [ -f "$file" ]; then
        cp "$file" "$staging/previous" || return 1
    fi
    if [ -n "$ver" ]; then
        mapping=$(awk -v name="$domain" '
            { sub(/#.*/, ""); for (i=2; i<=NF; i++) if (tolower($i)==name) print $1 }
        ' /etc/hosts) || return 1
        if [ -n "$mapping" ] && [ "$mapping" != '127.0.0.1' ]; then
            echo "[ERROR] $domain sudah memiliki entri lain di /etc/hosts."
            return 1
        fi
        alias_render "$domain" "$ver" > "$staging/new" || return 1
        mv "$staging/new" "$file" || return 1
    else
        rm "$file" || return 1
    fi

    if alias_nginx -t && { ! pid_running "$ROOT/logs/nginx.pid" || alias_nginx -s reload; }; then
        if [ -n "$ver" ]; then
            if [ -n "$mapping" ] || printf '%s\n' '' "127.0.0.1 $domain $marker" | sudo tee -a /etc/hosts >/dev/null; then
                echo "[OK] http://$domain:8080 (PHP $ver)"
                return 0
            fi
        elif ! grep -qxF "127.0.0.1 $domain $marker" /etc/hosts ||
            sudo sed -i '' "/^127\\.0\\.0\\.1 ${domain//./\\.} $marker\$/d" /etc/hosts; then
            echo "[OK] Alias $domain dihapus."
            return 0
        fi
    fi

    if [ -f "$staging/previous" ]; then
        mv "$staging/previous" "$file" || return 1
    else
        rm -f "$file" || return 1
    fi
    if pid_running "$ROOT/logs/nginx.pid"; then
        alias_nginx -s reload
    fi
    echo '[ERROR] Perubahan alias gagal. Konfigurasi sebelumnya dipulihkan.'
    return 1
)

alias_http_service() {
    local label='local.mydevenv-mac.http' action="$1" destination
    destination="/Library/LaunchDaemons/$label.plist"

    case "$action" in
        enable)
            if sudo launchctl print "system/$label" >/dev/null; then
                echo '[OK] Akses HTTP lokal sudah aktif.'
                return 0
            fi
            sudo install -o root -g wheel -m 644 "$ROOT/conf/$label.plist" "$destination" || return 1
            if ! sudo launchctl bootstrap system "$destination"; then
                sudo rm -f -- "$destination"
                echo '[ERROR] Port 80 gagal diaktifkan. Periksa apakah sedang dipakai.'
                return 1
            fi
            echo '[OK] Akses HTTP lokal aktif. Contoh: http://php5.local'
            ;;
        disable)
            if sudo launchctl print "system/$label" >/dev/null; then
                sudo launchctl bootout "system/$label" || return 1
            fi
            sudo rm -f -- "$destination" || return 1
            echo '[OK] Akses port 80 dinonaktifkan. Gunakan :8080.'
            ;;
    esac
}

submenu_domain_alias() {
    local choice domain index ver file
    while true; do
        clear
        echo 'Manage PHP Domain Aliases'
        echo
        echo ' [1] Tambah / Update Domain Alias'
        echo ' [2] Hapus Domain Alias'
        echo ' [3] Lihat Daftar Domain Alias'
        echo ' [4] Aktifkan akses HTTP tanpa :8080 (sudo)'
        echo ' [5] Nonaktifkan akses HTTP tanpa :8080 (sudo)'
        echo ' [0] Kembali ke Menu Utama'
        printf 'Pilih menu [0-5]: '
        read -r choice || exit 0
        case "$choice" in
            0) main_menu; return ;;
            1)
                if domain=$(alias_domain); then
                    for index in "${!PHP_VERSIONS[@]}"; do
                        printf ' [%d] PHP %s\n' "$((index + 1))" "${PHP_VERSIONS[$index]}"
                    done
                    printf 'Pilih versi PHP [1-%d]: ' "${#PHP_VERSIONS[@]}"
                    read -r choice || exit 0
                    if [[ "$choice" =~ ^[1-9]$ ]] && (( choice <= ${#PHP_VERSIONS[@]} )); then
                        ver="${PHP_VERSIONS[$((choice - 1))]}"
                        alias_apply "$domain" "$ver"
                    else
                        echo '[ERROR] Pilihan versi PHP tidak valid.'
                    fi
                fi ;;
            2) if domain=$(alias_domain); then alias_apply "$domain"; fi ;;
            3)
                local found=0
                for file in "$ROOT/conf/nginx/aliases/"*.conf; do
                    [ -f "$file" ] || continue
                    domain=${file##*/}
                    ver=$(sed -n '1s/^# PHP //p' "$file")
                    printf '  http://%s:8080 -> PHP %s\n' "${domain%.conf}" "$ver"
                    found=1
                done
                [ "$found" = 1 ] || echo 'Belum ada domain alias.' ;;
            4) alias_http_service enable ;;
            5) alias_http_service disable ;;
            *) echo 'Pilihan tidak valid.' ;;
        esac
        pause || exit 0
    done
}
