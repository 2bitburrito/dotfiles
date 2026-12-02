# Neovim completion through CLIProxyAPI

Minuet uses `gpt-6-luna` with reasoning disabled. No OpenAI API key is needed.
This community OAuth integration consumes your ChatGPT/Codex quota; model
availability depends on your account.

## Local setup (Linux)

Install the official CLIProxyAPI release as `~/.local/bin/cli-proxy-api`, then:

```sh
cd ~/dotfiles
stow cliproxyapi
python3 scripts/configure-cliproxyapi.py
~/.local/bin/cli-proxy-api -config ~/.local/state/cliproxyapi/config.yaml -codex-login
systemctl --user daemon-reload
systemctl --user enable --now cliproxyapi
```

OAuth credentials, the generated config, and the random local client token stay
outside this repository. Never commit or share them. The management interface
is disabled and the API listens only on `127.0.0.1:8317`.

For login from a remote shell, use `-codex-device-login` instead of
`-codex-login` (if your account permits device login).

## Keys

- `<leader>at`: toggle automatic AI completion globally (all buffers).
- Insert `Tab`: accept the suggestion, otherwise insert a normal Tab.
- Insert `Ctrl-j`: accept a word, otherwise insert a newline.
- Insert `Ctrl-]`: dismiss.

Restart Neovim after installation. Supermaven is disabled, not uninstalled.

## Forwarding

From another machine, tunnel to the machine hosting CLIProxyAPI:

```sh
ssh -N -L 8317:127.0.0.1:8317 user@proxy-host
```

On that client, use the same Minuet configuration and securely copy the proxy's
`~/.local/share/cliproxyapi/client-token` to the same path (mode `600`), or set
`LOCAL_AI_PROXY_TOKEN`. Do not copy the OAuth credentials. If local port 8317 is
busy, forward another port and set `AI_COMPLETION_ENDPOINT`, for example:

```sh
export AI_COMPLETION_ENDPOINT=http://127.0.0.1:18317/v1/chat/completions
```

## Troubleshooting

```sh
systemctl --user status cliproxyapi
journalctl --user -u cliproxyapi -n 50 --no-pager
```

Re-run the OAuth command if authentication fails. The service watches its auth
directory for new credentials. Stop it with `systemctl --user stop cliproxyapi`.
