"""Configuration file templates for dots-mail init (outside the public repo)."""

from __future__ import annotations

from pathlib import Path

MAIL_USAGE = """\
usage: dots-mail <command>

  init       create ~/.config/dots-local/mail/ templates (chmod 600) and ~/Maildir
  sync       run mbsync -a, index with notmuch, notify on new unread messages
  status     show protonmail-bridge state and unread counts per account
  open       launch aerc"""

MBSYNCRC_TEMPLATE = """\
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
"""

MSMTPRC_TEMPLATE = """\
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
"""

AERC_ACCOUNTS_TEMPLATE = """\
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
"""


def render_notmuch_config(maildir: Path) -> str:
    return f"""\
[database]
path={maildir}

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
"""


def render_next_steps(mail_cfg_dir: Path) -> str:
    return f"""
Next steps:
  1. For Proton Mail, sign in once (handles 2FA) and export its local TLS cert:
       protonmail-bridge --cli    # inside CLI: login, info, cert export {mail_cfg_dir}
       systemctl --user start protonmail-bridge
  2. Add your app/bridge passwords to SOPS (sops secrets/nixos.yaml):
       mail-gmail-password:  <Google 16-char App Password>
       mail-proton-password: <Bridge password from info above>
       mail-custom-password: <Custom domain mailbox / app password>
     Then run: nh os switch ~/dots   (decrypts them to /run/secrets/)
  3. Edit the templates in {mail_cfg_dir}/
  4. Run: dots-mail sync && aerc"""
