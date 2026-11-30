# dots-mail: local-first, privacy-clean terminal email helper
# (aerc + isync/mbsync + msmtp + notmuch + protonmail-bridge).
# All personal account details live outside the repo in ~/.config/dots-local/mail/.

MAIL_CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dots-local/mail"
MAILDIR="${HOME}/Maildir"
LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/dots-mail-sync.lock"

usage() {
    cat <<'EOF'
usage: dots-mail <command>

  init       create ~/.config/dots-local/mail/ templates (chmod 600) and ~/Maildir
  sync       run mbsync -a, index with notmuch, notify on new unread messages
  status     show protonmail-bridge state and unread counts per account
  open       launch aerc
EOF
}

write_if_missing() {
    local path="$1"
    if [ -e "$path" ]; then
        printf 'dots-mail: keeping existing %s\n' "$path"
        return 0
    fi
    cat >"$path"
    chmod 600 "$path"
    printf 'dots-mail: created %s\n' "$path"
}

cmd_init() {
    mkdir -p "$MAIL_CFG_DIR" "$MAILDIR/gmail" "$MAILDIR/proton" "$MAILDIR/custom"
    chmod 700 "$MAIL_CFG_DIR" "$MAILDIR"

    write_if_missing "$MAIL_CFG_DIR/mbsyncrc" <<'EOF'
# Local IMAP sync configuration (outside the public repo).
# Store app/bridge passwords in SOPS (`sops secrets/nixos.yaml`):
#   mail-gmail-password   (Google App Password for 2FA)
#   mail-proton-password  (Bridge password from `protonmail-bridge --cli`)
#   mail-custom-password  (Custom domain mailbox / app password)
# After `nh os switch ~/dots`, sops-nix decrypts them to /run/secrets/mail-*-password.

# --- Gmail (Google App Password in sops as mail-gmail-password) ---
# IMAPAccount gmail
# Host imap.gmail.com
# User you@gmail.com
# PassCmd "cat /run/secrets/mail-gmail-password"
# TLSType IMAPS
# CertificateFile /etc/ssl/certs/ca-certificates.crt
#
# IMAPStore gmail-remote
# Account gmail
#
# MaildirStore gmail-local
# SubFolders Verbatim
# Path ~/Maildir/gmail/
# Inbox ~/Maildir/gmail/INBOX
#
# Channel gmail
# Far :gmail-remote:
# Near :gmail-local:
# Patterns * !"[Gmail]/All Mail"
# Create Both
# Expunge Both
# SyncState *

# --- Proton Mail (run `protonmail-bridge --cli` once, put Bridge password in sops as mail-proton-password) ---
# IMAPAccount proton
# Host 127.0.0.1
# Port 1143
# User you@proton.me
# PassCmd "cat /run/secrets/mail-proton-password"
# TLSType STARTTLS
# # Proton Bridge uses a local self-signed cert; export it via `protonmail-bridge --cli` (`cert export`)
# CertificateFile ~/.config/dots-local/mail/proton-bridge.pem
#
# IMAPStore proton-remote
# Account proton
#
# MaildirStore proton-local
# SubFolders Verbatim
# Path ~/Maildir/proton/
# Inbox ~/Maildir/proton/INBOX
#
# Channel proton
# Far :proton-remote:
# Near :proton-local:
# Patterns * !"All Mail"
# Create Both
# Expunge Both
# SyncState *

# --- Custom domain IMAP (put mailbox/app password in sops as mail-custom-password) ---
# IMAPAccount custom
# Host imap.example.com
# Port 993
# User you@example.com
# PassCmd "cat /run/secrets/mail-custom-password"
# TLSType IMAPS
# CertificateFile /etc/ssl/certs/ca-certificates.crt
#
# IMAPStore custom-remote
# Account custom
#
# MaildirStore custom-local
# SubFolders Verbatim
# Path ~/Maildir/custom/
# Inbox ~/Maildir/custom/INBOX
#
# Channel custom
# Far :custom-remote:
# Near :custom-local:
# Patterns *
# Create Both
# Expunge Both
# SyncState *
EOF

    write_if_missing "$MAIL_CFG_DIR/msmtprc" <<'EOF'
# Local SMTP configuration (outside the public repo).
defaults
auth           on
tls            on
tls_trust_file /etc/ssl/certs/ca-certificates.crt
logfile        ~/.local/state/msmtp.log

# account gmail
# host smtp.gmail.com
# port 587
# from you@gmail.com
# user you@gmail.com
# passwordeval "cat /run/secrets/mail-gmail-password"

# account proton
# host 127.0.0.1
# port 1025
# tls_starttls on
# tls_trust_file ~/.config/dots-local/mail/proton-bridge.pem
# from you@proton.me
# user you@proton.me
# passwordeval "cat /run/secrets/mail-proton-password"

# account custom
# host smtp.example.com
# port 587
# from you@example.com
# user you@example.com
# passwordeval "cat /run/secrets/mail-custom-password"

# account default : custom
EOF

    write_if_missing "$MAIL_CFG_DIR/aerc-accounts.conf" <<'EOF'
# aerc accounts (chmod 600, outside the public repo).
# Uncomment and fill in the accounts you enabled in mbsyncrc / msmtprc.

# [Gmail]
# source        = maildir://~/Maildir/gmail
# outgoing      = msmtp -a gmail
# default       = INBOX
# from          = Your Name <you@gmail.com>
# check-mail-cmd = dots-mail sync
# check-mail    = 5m

# [Proton]
# source        = maildir://~/Maildir/proton
# outgoing      = msmtp -a proton
# default       = INBOX
# from          = Your Name <you@proton.me>
# check-mail-cmd = dots-mail sync
# check-mail    = 5m

# [Custom]
# source        = maildir://~/Maildir/custom
# outgoing      = msmtp -a custom
# default       = INBOX
# from          = Your Name <you@example.com>
# check-mail-cmd = dots-mail sync
# check-mail    = 5m
EOF

    write_if_missing "$MAIL_CFG_DIR/notmuch-config" <<EOF
[database]
path=$MAILDIR

[user]
name=User
primary_email=you@example.com
other_email=

[new]
tags=unread;inbox;
ignore=.mbsyncstate;.uidvalidity;.mbsyncstate.lock;.mbsyncstate.journal;

[search]
exclude_tags=deleted;spam;

[maildir]
synchronize_flags=true
EOF

    cat <<EOF

Next steps:
  1. For Proton Mail, sign in once (handles 2FA) and export its local TLS cert:
       protonmail-bridge --cli    # inside CLI: login, info, cert export $MAIL_CFG_DIR
       systemctl --user start protonmail-bridge
  2. Add your app/bridge passwords to SOPS (sops secrets/nixos.yaml):
       mail-gmail-password:  <Google 16-char App Password>
       mail-proton-password: <Bridge password from info above>
       mail-custom-password: <Custom domain mailbox / app password>
     Then run: nh os switch ~/dots   (decrypts them to /run/secrets/)
  3. Edit the templates in $MAIL_CFG_DIR/
  4. Run: dots-mail sync && aerc
EOF
}

cmd_sync() {
    if [ ! -s "$MAIL_CFG_DIR/mbsyncrc" ]; then
        echo "dots-mail: $MAIL_CFG_DIR/mbsyncrc not configured — run: dots-mail init" >&2
        exit 1
    fi

    # After `dots-mail init`, all channels are commented out until the user
    # enables one; exit cleanly so dots-mail-sync.timer doesn't fail every 5 min.
    if ! grep -qE '^[[:space:]]*Channel[[:space:]]+' "$MAIL_CFG_DIR/mbsyncrc"; then
        exit 0
    fi

    exec 9>"$LOCK_FILE"
    flock -n 9 || exit 0

    local before=0 after=0 diff=0
    if [ -f "$MAIL_CFG_DIR/notmuch-config" ] && [ -d "$MAILDIR/.notmuch" ]; then
        before=$(notmuch count tag:unread 2>/dev/null || echo 0)
    fi

    mbsync -c "$MAIL_CFG_DIR/mbsyncrc" -a

    if [ -f "$MAIL_CFG_DIR/notmuch-config" ]; then
        notmuch new --quiet 2>/dev/null || true
        after=$(notmuch count tag:unread 2>/dev/null || echo 0)
        diff=$((after - before))
        if [ "$diff" -gt 0 ]; then
            notify-send -a dots-mail -i mail-unread "New mail" "$diff new unread message(s) ($after total)" || true
        fi
    fi
}

cmd_status() {
    printf 'protonmail-bridge: %s\n' "$(systemctl --user is-active protonmail-bridge.service 2>/dev/null || echo inactive)"
    printf 'sync timer:        %s\n' "$(systemctl --user is-active dots-mail-sync.timer 2>/dev/null || echo inactive)"
    if [ -d "$MAILDIR/.notmuch" ]; then
        printf 'unread total:      %s\n' "$(notmuch count tag:unread 2>/dev/null || echo 0)"
        for acct in gmail proton custom; do
            if [ -d "$MAILDIR/$acct" ]; then
                printf '  %-16s %s unread\n' "$acct:" "$(notmuch count "path:$acct/** and tag:unread" 2>/dev/null || echo 0)"
            fi
        done
    else
        echo "notmuch database not initialized yet (run: dots-mail init && dots-mail sync)"
    fi
}

case "${1:-help}" in
    init)   cmd_init ;;
    sync)   cmd_sync ;;
    status) cmd_status ;;
    open)   exec aerc ;;
    -h|--help|help) usage ;;
    *) usage >&2; exit 2 ;;
esac
