#!/usr/bin/env python3
"""Generate private CLIProxyAPI configuration without putting secrets in dotfiles."""

from pathlib import Path
import os
import secrets


def main():
    home = Path.home()
    data = home / ".local/share/cliproxyapi"
    state = home / ".local/state/cliproxyapi"
    for directory in (data, data / "auth", state):
        directory.mkdir(parents=True, exist_ok=True, mode=0o700)
        directory.chmod(0o700)

    token_path = data / "client-token"
    if not token_path.exists():
        fd = os.open(token_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "w") as output:
            output.write(secrets.token_hex(32) + "\n")
    token_path.chmod(0o600)
    token = token_path.read_text().strip()
    if len(token) != 64 or any(c not in "0123456789abcdef" for c in token):
        raise ValueError("Existing client token must be 64 lowercase hexadecimal characters")

    template = home / ".config/cliproxyapi/config.template.yaml"
    config = state / "config.yaml"
    temporary = state / "config.yaml.tmp"
    fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w") as output:
        output.write(template.read_text().replace("__LOCAL_CLIENT_TOKEN__", token))
    temporary.replace(config)
    print(f"Private config written to {config}; client token kept in {token_path}")


if __name__ == "__main__":
    main()
