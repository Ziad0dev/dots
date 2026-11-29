---
name: code-review
description: >-
  Structured code and security review of uncommitted changes, a branch diff, or
  specified files. Checks correctness, edge cases, failure modes, security,
  privacy, and documentation sync.
---

# Code & Security Review

Perform a thorough, high-signal review of the target changes (default: `git diff` + untracked files in `git status`).

## 1. Gather Context
- Inspect `git status` and `git diff` (or the specified files/commits).
- Read surrounding code and relevant docs to understand invariants and existing helpers.

## 2. Review Checklist

### Correctness & Failure Modes
- Off-by-one errors, race conditions, lock ordering, resource leaks, lifetime bugs.
- Behavior on failure: offline/network errors, missing files, partial downloads/writes, interrupted runs, service restarts.
- Idempotency: is it safe to rerun? Does a failed run preserve the previous good state?
- Portability: does it work across every host/profile/platform that imports it?

### Security & Privacy
- Untrusted input handling (shell quoting, command/argument injection, XSS/`innerHTML`, unsafe deserialization).
- Secrets: never in Nix store, argv, `Environment=`, logs, or tracked plaintext files.
- Least privilege: systemd sandboxing, narrow polkit rules, loopback binding, per-interface firewall rules.
- Public-repo privacy: no machine-specific hardware models/serials/UUIDs (unless intended), personal info, emails, or IPs.

### Maintainability & Docs
- Minimal change reusing existing helpers/options; comments explain *why*, not *what*.
- Matching docs, option descriptions, and tests updated in the same change.

## 3. Report Format
- Group findings by severity: **Critical**, **High**, **Medium**, **Low**.
- For each finding, include a clickable `file://` link with line numbers, explain the concrete impact, and propose a minimal fix.
- If no issues are found, say so concisely and note any validation gaps (things that couldn't be tested).
