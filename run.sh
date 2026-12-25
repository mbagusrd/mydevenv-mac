#!/usr/bin/env bash
# run.sh — Control panel interaktif (padanan run.bat di varian Windows).
set -u
source "$(cd "$(dirname "$0")" && pwd)/common.sh"
load_env
source "$ROOT/domain-aliases.sh"

pause() { printf "\nTekan Enter untuk kembali ke menu..."; read -r; }

# ---- Status helpers ----
any_fpm_running() { port_in_use "${FPM_PORT[8.4]}" || port_in_use "${FPM_PORT[8.3]}" || port_in_use "${FPM_PORT[8.2]}" || port_in_use "${FPM_PORT[7.4]}" || port_in_use "${FPM_PORT[5.6]}"; }
on_off() { if [ "$1" = "1" ]; then echo "[ON]"; else echo "[OFF]"; fi; }

current_active_php() {
    local port
    port=$(grep -oE '[0-9]{4}' "$ROOT/conf/nginx/default_php.conf" 2>/dev/null || echo "")
    case "$port" in
        9056) echo "5.6" ;;
        9074) echo "7.4" ;;
        9082) echo "8.2" ;;
        9083) echo "8.3" ;;
        9084) echo "8.4" ;;
        *) echo "${DEFAULT_PHP_VERSION:-unknown}" ;;
    esac
}

# ---- PATH management (macOS: ~/.zshrc & ~/.bash_profile) ----
path_add() {
    local f
    for f in "$HOME/.zshrc" "$HOME/.bash_profile"; do
        [ -f "$f" ] || touch "$f"
        # Hapus entri lama jika ada agar formatnya ter-update
        if grep -qs "MYDEVENV-MAC PATH BEGIN" "$f"; then
            sed -i '' '/# MYDEVENV-MAC PATH BEGIN/,/# MYDEVENV-MAC PATH END/d' "$f"
        fi
        cat >> "$f" <<EOF

# MYDEVENV-MAC PATH BEGIN
export PATH="$ROOT/bin:\$(brew --prefix mariadb 2>/dev/null || echo /opt/homebrew/opt/mariadb)/bin:\$PATH"
# MYDEVENV-MAC PATH END
EOF
        echo "[OK] PATH mydevenv-mac ditambahkan di awal (prioritas) pada $f"
    done
    echo "Catatan: buka jendela Terminal baru atau jalankan: source ~/.zshrc"
}

path_remove() {
    local f
    for f in "$HOME/.zshrc" "$HOME/.bash_profile"; do
        if grep -qs "MYDEVENV-MAC PATH BEGIN" "$f"; then
            sed -i '' '/# MYDEVENV-MAC PATH BEGIN/,/# MYDEVENV-MAC PATH END/d' "$f"
            echo "[OK] Entri PATH dihapus dari $f"
        else
            echo "[SKIP] $f tidak memiliki entri PATH mydevenv-mac."
        fi
    done
}

main_menu() {
    clear
    load_env
    echo "======================================================="
    echo "          MyDevEnv-mac - Portable Dev Control Panel"
    echo "======================================================="
    echo
    local s_nginx s_mdb s_php active_php
    s_nginx=$(on_off "$(port_in_use 8080 && echo 1 || echo 0)")
    s_mdb=$(on_off "$(port_in_use "$MARIADB_PORT" && echo 1 || echo 0)")
    s_php=$(on_off "$(any_fpm_running && echo 1 || echo 0)")
    active_php=$(current_active_php)
    echo "Status Services:"
    echo "  Nginx   : $s_nginx (Port 8080, 8056, 8074, 8082, 8083, 8084)"
    echo "  MariaDB : $s_mdb (Port $MARIADB_PORT)"
    echo "  PHP-FPM : $s_php (Default Port 8080: PHP $active_php)"
    echo
    echo "-------------------------------------------------------"
    echo " [1] Start All Services (Background)"
    echo " [2] Stop All Services"
    echo " [3] Restart All Services"
    echo " [4] Switch Default PHP Version (Port 8080)"
    echo " [5] Open Dev Terminal (cmd.sh with PATH)"
    echo " [6] Open Web in Browser (http://localhost:8080)"
    echo " [7] Install / Re-install Dependencies (install.sh)"
    echo " [8] Check Status Details"
    echo " [9] Manage User PATH (Add/Remove from shell profile)"
    echo " [A] Manage PHP Domain Aliases (e.g. php5.local)"
    echo " [10] Manage MySQL/MariaDB Users & Passwords"
    echo " [0] Exit"
    echo "-------------------------------------------------------"
    printf "Pilih menu [0-10, A]: "
    read -r choice || exit 0
    case "$choice" in
        1) action_start ;;
        2) action_stop ;;
        3) action_restart ;;
        4) submenu_switch_php ;;
        5) action_terminal ;;
        6) action_browser ;;
        7) action_install ;;
        8) action_status ;;
        9) submenu_path ;;
        A|a) submenu_domain_alias ;;
        10) submenu_mariadb_users ;;
        0) exit 0 ;;
        *) echo "Pilihan tidak valid."; sleep 2; main_menu ;;
    esac
}

action_start() {
    echo; echo "Menjalankan services di background..."
    "$ROOT/start.sh" | tail -n 3
    pause; main_menu
}

action_stop() {
    echo; echo "Menghentikan seluruh services..."
    "$ROOT/stop.sh"
    sleep 1; pause; main_menu
}

action_restart() {
    echo; echo "Me-restart services..."
    "$ROOT/stop.sh"
    sleep 1
    "$ROOT/start.sh" | tail -n 3
    pause; main_menu
}

submenu_switch_php() {
    clear
    load_env
    local active_php
    active_php=$(current_active_php)
    echo "======================================================="
    echo "              Switch Default PHP Version"
    echo "======================================================="
    echo
    echo "PHP aktif saat ini pada Port 8080: PHP $active_php"
    echo
    echo " [1] PHP 5.6 (Port 8056)"
    echo " [2] PHP 7.4 (Port 8074)"
    echo " [3] PHP 8.2 (Port 8082)"
    echo " [4] PHP 8.3 (Port 8083)"
    echo " [5] PHP 8.4 (Port 8084)"
    echo " [0] Kembali ke Menu Utama"
    echo "-------------------------------------------------------"
    printf "Pilih versi [0-5]: "
    read -r php_choice || exit 0
    [ "$php_choice" = "0" ] && { main_menu; return; }
    case "$php_choice" in
        1) NEW_VER="5.6" ;; 2) NEW_VER="7.4" ;; 3) NEW_VER="8.2" ;;
        4) NEW_VER="8.3" ;; 5) NEW_VER="8.4" ;;
        *) echo "Pilihan tidak valid."; sleep 2; submenu_switch_php; return ;;
    esac
    echo "fastcgi_pass 127.0.0.1:${FPM_PORT[$NEW_VER]};" > "$ROOT/conf/nginx/default_php.conf"
    sed -i '' "s|^DEFAULT_PHP_VERSION=.*|DEFAULT_PHP_VERSION=$NEW_VER|" "$ROOT/.env"
    if port_in_use 8080; then
        "$(brew_prefix)/opt/nginx/bin/nginx" -p "$ROOT/" -c "$ROOT/conf/nginx/nginx.conf" -s reload
    fi
    echo; echo "[OK] Default PHP diubah ke PHP $NEW_VER!"
    sleep 2; main_menu
}

action_terminal() {
    # Buka Terminal.app baru dengan cmd.sh
    open -a Terminal "$ROOT/cmd.sh" 2>/dev/null || osascript -e "tell app \"Terminal\" to do script \"$ROOT/cmd.sh\"" >/dev/null 2>&1
    echo "Terminal dev dibuka."
    sleep 1; main_menu
}

action_browser() {
    open "http://localhost:8080"
    echo "Dibuka di browser: http://localhost:8080"
    sleep 1; main_menu
}

action_install() {
    clear
    echo "======================================================="
    echo "          Install / Re-install Dependencies"
    echo "======================================================="
    echo
    echo "Menu ini menjalankan install.sh untuk mengunduh dan"
    echo "menginstal komponen yang belum lengkap."
    echo
    echo " [1] Lanjutkan Instalasi"
    echo " [0] Batal / Kembali ke Menu Utama"
    echo "-------------------------------------------------------"
    printf "Pilih [0/1]: "
    read -r ins_choice || exit 0
    if [ "$ins_choice" = "1" ]; then
        "$ROOT/install.sh"
        pause
    fi
    main_menu
}

action_status() {
    clear
    echo "======================================================="
    echo "                 Detail Status Process"
    echo "======================================================="
    echo
    echo "[Process List]"
    ps aux | grep -E "nginx|mariadbd|php-fpm" | grep -v grep || echo "Tidak ada process aktif."
    echo
    echo "[Listening Ports]"
    lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null | grep -E ":(8080|8056|8074|8082|8083|8084|$MARIADB_PORT|9056|9074|9082|9083|9084)\b" || echo "Tidak ada port aktif."
    echo
    echo "[Service Summary]"
    "$ROOT/status.sh"
    pause; main_menu
}

submenu_path() {
    clear
    echo "======================================================="
    echo "            Manage User PATH (macOS)"
    echo "======================================================="
    echo
    echo "Menambahkan folder project (bin/) dan MariaDB client"
    echo "ke PATH shell (~/.zshrc & ~/.bash_profile) agar 'php',"
    echo "'composer', dan 'mysql' bisa dipanggil di Terminal mana pun."
    echo
    echo " [1] Tambahkan ke User PATH (Permanent)"
    echo " [2] Hapus dari User PATH"
    echo " [0] Kembali ke Menu Utama"
    echo "-------------------------------------------------------"
    printf "Pilih menu [0-2]: "
    read -r path_opt || exit 0
    case "$path_opt" in
        0) main_menu ;;
        1) path_add; pause; main_menu ;;
        2) path_remove; pause; main_menu ;;
        *) echo "Pilihan tidak valid."; sleep 2; submenu_path ;;
    esac
}

# ---- MariaDB User & Password Management ----
mdb_sql_escape() {
    printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e "s/'/\\\\'/g"
}

mdb_exec() {
    local sql="$1"
    if [ -n "${MARIADB_ROOT_PASSWORD:-}" ]; then
        MYSQL_PWD="$MARIADB_ROOT_PASSWORD" "$(mdb_bin_dir)/mariadb" --socket="$(mdb_socket)" -u root -t -e "$sql"
    else
        "$(mdb_bin_dir)/mariadb" --socket="$(mdb_socket)" -u root -t -e "$sql"
    fi
}

mdb_read_password() {
    local prompt="${1:-Password}"
    local p1 p2
    printf "%s: " "$prompt" >&2
    read -rs p1 || return 1
    echo >&2
    printf "Konfirmasi %s: " "$prompt" >&2
    read -rs p2 || return 1
    echo >&2
    if [ "$p1" != "$p2" ]; then
        echo "[ERROR] Password dan konfirmasi tidak cocok." >&2
        return 1
    fi
    printf '%s' "$p1"
}

mdb_update_env_root_pass() {
    local new_pass="$1"
    local tmp_env="$ROOT/.env.tmp"
    grep -v '^MARIADB_ROOT_PASSWORD=' "$ROOT/.env" > "$tmp_env" 2>/dev/null || true
    printf 'MARIADB_ROOT_PASSWORD=%s\n' "$new_pass" >> "$tmp_env"
    mv "$tmp_env" "$ROOT/.env"
    MARIADB_ROOT_PASSWORD="$new_pass"
}

mdb_list_users() {
    echo
    echo "[Daftar User MariaDB]"
    mdb_exec "SELECT User, Host, plugin FROM mysql.user ORDER BY User, Host;"
}

mdb_create_user() {
    local uname uhost upass priv_opt dbname u_esc h_esc p_esc db_esc
    echo
    printf "Username baru: "
    read -r uname || return
    if [ -z "$uname" ]; then
        echo "[ERROR] Username tidak boleh kosong."
        return
    fi
    printf "Host [default: localhost, atau %% untuk semua]: "
    read -r uhost || return
    uhost="${uhost:-localhost}"

    upass=$(mdb_read_password "Password") || return

    echo
    echo "Pilih hak akses (privileges):"
    echo " [1] ALL PRIVILEGES ON *.* (Admin / semua database)"
    echo " [2] ALL PRIVILEGES pada database tertentu"
    echo " [3] Tanpa hak akses khusus (USAGE only)"
    printf "Pilih [1-3, default 1]: "
    read -r priv_opt || return
    priv_opt="${priv_opt:-1}"

    u_esc=$(mdb_sql_escape "$uname")
    h_esc=$(mdb_sql_escape "$uhost")
    p_esc=$(mdb_sql_escape "$upass")

    local sql="CREATE USER '${u_esc}'@'${h_esc}' IDENTIFIED BY '${p_esc}';"
    case "$priv_opt" in
        1)
            sql="$sql GRANT ALL PRIVILEGES ON *.* TO '${u_esc}'@'${h_esc}' WITH GRANT OPTION;"
            ;;
        2)
            printf "Nama database: "
            read -r dbname || return
            if [ -z "$dbname" ]; then
                echo "[ERROR] Nama database tidak boleh kosong."
                return
            fi
            db_esc=$(printf '%s' "$dbname" | sed 's/`/``/g')
            sql="$sql GRANT ALL PRIVILEGES ON \`${db_esc}\`.* TO '${u_esc}'@'${h_esc}';"
            ;;
        3) ;;
        *)
            echo "[ERROR] Pilihan hak akses tidak valid."
            return
            ;;
    esac
    sql="$sql FLUSH PRIVILEGES;"

    if mdb_exec "$sql"; then
        echo "[OK] User '${uname}'@'${uhost}' berhasil dibuat."
    else
        echo "[ERROR] Gagal membuat user '${uname}'@'${uhost}'."
    fi
}

mdb_change_password() {
    local uname uhost new_pass u_esc h_esc p_esc
    mdb_list_users
    echo
    printf "Username yang akan diubah passwordnya [default: root]: "
    read -r uname || return
    uname="${uname:-root}"
    printf "Host [default: localhost]: "
    read -r uhost || return
    uhost="${uhost:-localhost}"

    new_pass=$(mdb_read_password "Password baru") || return

    u_esc=$(mdb_sql_escape "$uname")
    h_esc=$(mdb_sql_escape "$uhost")
    p_esc=$(mdb_sql_escape "$new_pass")

    if mdb_exec "ALTER USER '${u_esc}'@'${h_esc}' IDENTIFIED BY '${p_esc}'; FLUSH PRIVILEGES;"; then
        echo "[OK] Password untuk '${uname}'@'${uhost}' berhasil diperbarui."
        if [ "$uname" = "root" ] && { [ "$uhost" = "localhost" ] || [ "$uhost" = "127.0.0.1" ]; }; then
            mdb_update_env_root_pass "$new_pass"
            echo "[INFO] MARIADB_ROOT_PASSWORD di .env ikut diperbarui."
        fi
    else
        echo "[ERROR] Gagal mengubah password untuk '${uname}'@'${uhost}'."
    fi
}

mdb_delete_user() {
    local uname uhost confirm u_esc h_esc
    mdb_list_users
    echo
    printf "Username yang akan dihapus: "
    read -r uname || return
    if [ -z "$uname" ]; then
        echo "[ERROR] Username tidak boleh kosong."
        return
    fi
    printf "Host [default: localhost]: "
    read -r uhost || return
    uhost="${uhost:-localhost}"

    if [ "$uname" = "root" ]; then
        echo "[PERINGATAN] Menghapus user 'root' dapat mengunci akses admin database!"
    fi
    printf "Yakin hapus user '%s'@'%s'? [y/N]: " "$uname" "$uhost"
    read -r confirm || return
    case "$confirm" in
        [yY]|[yY][eE][sS])
            u_esc=$(mdb_sql_escape "$uname")
            h_esc=$(mdb_sql_escape "$uhost")
            if mdb_exec "DROP USER '${u_esc}'@'${h_esc}'; FLUSH PRIVILEGES;"; then
                echo "[OK] User '${uname}'@'${uhost}' berhasil dihapus."
            else
                echo "[ERROR] Gagal menghapus user '${uname}'@'${uhost}'."
            fi
            ;;
        *)
            echo "Dibatalkan."
            ;;
    esac
}

submenu_mariadb_users() {
    clear
    load_env
    echo "======================================================="
    echo "         Manage MySQL/MariaDB Users & Passwords"
    echo "======================================================="
    echo
    if ! port_in_use "$MARIADB_PORT" && [ ! -S "$(mdb_socket)" ]; then
        echo "[PERINGATAN] MariaDB belum berjalan (Port $MARIADB_PORT)."
        echo "Jalankan service terlebih dahulu melalui menu [1] Start All Services."
        pause
        main_menu
        return
    fi
    echo "MariaDB aktif di Port $MARIADB_PORT (socket: $(mdb_socket))"
    echo
    echo " [1] Lihat Daftar User"
    echo " [2] Tambah User Baru"
    echo " [3] Ubah Password User (termasuk root)"
    echo " [4] Hapus User"
    echo " [0] Kembali ke Menu Utama"
    echo "-------------------------------------------------------"
    printf "Pilih menu [0-4]: "
    read -r mdb_opt || exit 0
    case "$mdb_opt" in
        0) main_menu ;;
        1) mdb_list_users; pause; submenu_mariadb_users ;;
        2) mdb_create_user; pause; submenu_mariadb_users ;;
        3) mdb_change_password; pause; submenu_mariadb_users ;;
        4) mdb_delete_user; pause; submenu_mariadb_users ;;
        *) echo "Pilihan tidak valid."; sleep 2; submenu_mariadb_users ;;
    esac
}

main_menu
