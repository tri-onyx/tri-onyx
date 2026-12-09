import Config

# Runtime configuration from environment variables
# These are read at application startup, not compile time

# Only override from env vars when not in test (test uses config/test.exs values)
unless config_env() == :test do
  config :tri_onyx,
    agents_dir: System.get_env("TRI_ONYX_AGENTS_DIR", "./workspace/trees/_ro/definitions"),
    audit_dir: System.get_env("TRI_ONYX_AUDIT_DIR", "~/.tri-onyx/audit"),
    workspace_dir: System.get_env("TRI_ONYX_WORKSPACE_DIR", "./workspace"),
    port: String.to_integer(System.get_env("TRI_ONYX_PORT", "4000")),
    # uid/gid the agent containers run as (tri_onyx = HOST_UID). The gateway
    # checks out working trees as its own user (root in the container), so
    # RepoStore hands tree ownership to this uid after every sync. Unset →
    # chown is skipped (dev runs where gateway and agent share a user).
    tree_owner_uid: System.get_env("TRI_ONYX_HOST_UID"),
    tree_owner_gid: System.get_env("TRI_ONYX_HOST_GID")
end

# Claude API token — passed through to agent runtime processes
if token = System.get_env("CLAUDE_CODE_OAUTH_TOKEN") do
  config :tri_onyx, claude_token: token
end

# Browser origins allowed to call the gateway API cross-origin (the
# dashboard's SSE stream). Comma-separated; defaults to the dashboard on
# localhost:8080 / 127.0.0.1:8080 (see TriOnyx.Router.cors/2).
if cors_origins = System.get_env("TRI_ONYX_CORS_ORIGINS") do
  config :tri_onyx,
    cors_allowed_origins: cors_origins |> String.split(",", trim: true) |> Enum.map(&String.trim/1)
end

# Shared secret for connector authentication
if connector_token = System.get_env("TRI_ONYX_CONNECTOR_TOKEN") do
  config :tri_onyx, connector_token: connector_token
end

# Email connector — IMAP polling + SMTP sending
# Only enabled when TRI_ONYX_IMAP_HOST is set
if imap_host = System.get_env("TRI_ONYX_IMAP_HOST") do
  config :tri_onyx, :email,
    imap: %{
      host: imap_host,
      port: String.to_integer(System.get_env("TRI_ONYX_IMAP_PORT", "993")),
      username: System.get_env("TRI_ONYX_IMAP_USERNAME", ""),
      password: System.get_env("TRI_ONYX_IMAP_PASSWORD", ""),
      ssl: System.get_env("TRI_ONYX_IMAP_SSL", "true") == "true",
      poll_interval_ms:
        String.to_integer(System.get_env("TRI_ONYX_IMAP_POLL_INTERVAL", "300000")),
      agent_name: System.get_env("TRI_ONYX_EMAIL_AGENT", "email")
    },
    smtp: %{
      host: System.get_env("TRI_ONYX_SMTP_HOST", imap_host),
      port: String.to_integer(System.get_env("TRI_ONYX_SMTP_PORT", "587")),
      username:
        System.get_env(
          "TRI_ONYX_SMTP_USERNAME",
          System.get_env("TRI_ONYX_IMAP_USERNAME", "")
        ),
      password:
        System.get_env(
          "TRI_ONYX_SMTP_PASSWORD",
          System.get_env("TRI_ONYX_IMAP_PASSWORD", "")
        ),
      ssl: System.get_env("TRI_ONYX_SMTP_SSL", "true") == "true"
    }
end

# GitHub connector — per-repo fine-grained tokens for the gateway-mediated
# GitHub tool. Format: "owner/repo=github_pat_...,other/repo=github_pat_..."
# A "default=github_pat_..." entry is the fallback for repos without an
# explicit token. Only enabled when TRI_ONYX_GITHUB_TOKENS is set
if github_tokens = System.get_env("TRI_ONYX_GITHUB_TOKENS") do
  tokens =
    github_tokens
    |> String.split(",", trim: true)
    |> Enum.flat_map(fn pair ->
      case String.split(pair, "=", parts: 2) do
        [repo, token] -> [{String.trim(repo), String.trim(token)}]
        _ -> []
      end
    end)
    |> Map.new()

  config :tri_onyx, :github,
    tokens: tokens,
    bot_name: System.get_env("TRI_ONYX_GITHUB_BOT_NAME", "TriOnyx Agent"),
    bot_email:
      System.get_env(
        "TRI_ONYX_GITHUB_BOT_EMAIL",
        "tri-onyx-agent@users.noreply.github.com"
      )
end

# Calendar connector — CalDAV polling + event management
# Only enabled when TRI_ONYX_CALDAV_URL is set
if caldav_url = System.get_env("TRI_ONYX_CALDAV_URL") do
  config :tri_onyx, :calendar,
    caldav: %{
      url: caldav_url,
      username: System.get_env("TRI_ONYX_CALDAV_USERNAME", ""),
      password: System.get_env("TRI_ONYX_CALDAV_PASSWORD", ""),
      calendar_base_path:
        System.get_env(
          "TRI_ONYX_CALDAV_BASE_PATH",
          "/caldav"
        ),
      calendars:
        System.get_env("TRI_ONYX_CALDAV_CALENDARS", "personal")
        |> String.split(",", trim: true)
        |> Enum.map(&String.trim/1),
      poll_interval_ms:
        String.to_integer(System.get_env("TRI_ONYX_CALDAV_POLL_INTERVAL", "900000")),
      agent_name: System.get_env("TRI_ONYX_CALENDAR_AGENT", "calendar")
    }
end
