defmodule EarssSourceZsxq.Config do
  @moduledoc """
  Operator configuration for the zsxq adapter.

  Prefer process environment (also loaded from host `earss.env`):

  ## Auth (either static **or** CookieCloud)

    * `EARSS_ZSXQ_ACCESS_TOKEN` — browser `zsxq_access_token` value
    * `ZSXQ_ACCESS_TOKEN` — fallback if `EARSS_ZSXQ_*` is unset (RSSHub-compatible)
    * `EARSS_ZSXQ_COOKIE` — optional full Cookie header (wins over token-only)
    * `EARSS_ZSXQ_COOKIE_CLOUD_URL` — base URL, e.g. `http://192.168.9.100:4000`
    * `EARSS_ZSXQ_COOKIE_CLOUD_UUID` — CookieCloud uuid
    * `EARSS_ZSXQ_COOKIE_CLOUD_TOKEN` — Bearer token
    * `EARSS_ZSXQ_COOKIE_CLOUD_DOMAIN` — default `zsxq.com`
    * `EARSS_ZSXQ_COOKIE_CLOUD_FORMAT` — `raw` (default) or `header`
    * `EARSS_ZSXQ_COOKIE_CLOUD_CACHE_MS` — default `300000` (5 min)

  Cookie resolution order: **static cookie/token first**, else CookieCloud.

  ## Other

    * `EARSS_ZSXQ_USER_AGENT` — optional
    * `EARSS_ZSXQ_HTTP_TIMEOUT_MS` — default `15000`
    * `EARSS_ZSXQ_LIMIT` — topics per poll, default `20`, max `30`
    * `EARSS_ZSXQ_DEFAULT_SCOPE` — default `all`

  Application env (`config :earss_source_zsxq, ...`) is also read.
  **Never** put tokens in `adapter_config` or git.
  """

  alias EarssSourceZsxq.CookieCloud

  @default_ua "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 " <>
                "(KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"

  @scopes ~w(all digests by_owner questions tasks)

  @doc "Allowed topic scopes (RSSHub-compatible)."
  @spec scopes() :: [String.t()]
  def scopes, do: @scopes

  @doc "Access token string from static env only, or nil."
  @spec access_token() :: String.t() | nil
  def access_token do
    case app_get(:access_token) ||
           System.get_env("EARSS_ZSXQ_ACCESS_TOKEN") ||
           System.get_env("ZSXQ_ACCESS_TOKEN") do
      nil -> nil
      "" -> nil
      s when is_binary(s) -> String.trim(s)
      _ -> nil
    end
  end

  @doc """
  Resolve Cookie header string.

  1. Static `EARSS_ZSXQ_COOKIE` / app `:cookie`
  2. Else static token → `zsxq_access_token=<token>;`
  3. Else CookieCloud when configured

  Options: `:force` — refresh CookieCloud cache.
  """
  @spec cookie_header(keyword()) :: String.t() | nil
  def cookie_header(opts \\ []) do
    case static_cookie_header() do
      s when is_binary(s) and s != "" ->
        s

      _ ->
        case CookieCloud.fetch(opts) do
          {:ok, s} -> s
          {:error, _} -> nil
        end
    end
  end

  @doc "Static cookie/token only (no CookieCloud)."
  @spec static_cookie_header() :: String.t() | nil
  def static_cookie_header do
    case full_cookie() do
      s when is_binary(s) and s != "" ->
        s

      _ ->
        case access_token() do
          nil -> nil
          token -> "zsxq_access_token=#{token};"
        end
    end
  end

  @spec cookie_source() :: :static | :cookie_cloud | :none
  def cookie_source do
    cond do
      present?(static_cookie_header()) -> :static
      match?({:ok, _}, CookieCloud.config()) -> :cookie_cloud
      true -> :none
    end
  end

  @spec cookie_cloud_base_url() :: String.t() | nil
  def cookie_cloud_base_url,
    do: trim_env(app_get(:cookie_cloud_url) || System.get_env("EARSS_ZSXQ_COOKIE_CLOUD_URL"))

  @spec cookie_cloud_uuid() :: String.t() | nil
  def cookie_cloud_uuid,
    do: trim_env(app_get(:cookie_cloud_uuid) || System.get_env("EARSS_ZSXQ_COOKIE_CLOUD_UUID"))

  @spec cookie_cloud_token() :: String.t() | nil
  def cookie_cloud_token,
    do: trim_env(app_get(:cookie_cloud_token) || System.get_env("EARSS_ZSXQ_COOKIE_CLOUD_TOKEN"))

  @spec cookie_cloud_domain() :: String.t()
  def cookie_cloud_domain do
    case trim_env(
           app_get(:cookie_cloud_domain) || System.get_env("EARSS_ZSXQ_COOKIE_CLOUD_DOMAIN")
         ) do
      nil -> "zsxq.com"
      d -> d
    end
  end

  @doc "Export format: `raw` (JSON array, default) or `header`."
  @spec cookie_cloud_format() :: String.t()
  def cookie_cloud_format do
    case trim_env(
           app_get(:cookie_cloud_format) || System.get_env("EARSS_ZSXQ_COOKIE_CLOUD_FORMAT")
         ) do
      "header" -> "header"
      "raw" -> "raw"
      nil -> "raw"
      other ->
        # allow only known values; fall back to raw
        if other in ["json", "cookies"], do: "raw", else: "raw"
    end
  end

  @spec cookie_cloud_cache_ms() :: pos_integer()
  def cookie_cloud_cache_ms do
    parse_pos_int(
      app_get(:cookie_cloud_cache_ms) || System.get_env("EARSS_ZSXQ_COOKIE_CLOUD_CACHE_MS"),
      300_000
    )
  end

  @spec user_agent() :: String.t()
  def user_agent do
    case app_get(:user_agent) || System.get_env("EARSS_ZSXQ_USER_AGENT") do
      nil -> @default_ua
      "" -> @default_ua
      s when is_binary(s) -> s
      _ -> @default_ua
    end
  end

  @spec http_timeout_ms() :: pos_integer()
  def http_timeout_ms do
    parse_pos_int(
      app_get(:http_timeout_ms) || System.get_env("EARSS_ZSXQ_HTTP_TIMEOUT_MS"),
      15_000
    )
  end

  @doc "Topics per request, clamped to 1..30."
  @spec limit() :: pos_integer()
  def limit do
    n = parse_pos_int(app_get(:limit) || System.get_env("EARSS_ZSXQ_LIMIT"), 20)
    n |> max(1) |> min(30)
  end

  @spec default_scope() :: String.t()
  def default_scope do
    case app_get(:default_scope) || System.get_env("EARSS_ZSXQ_DEFAULT_SCOPE") do
      s when is_binary(s) ->
        s = String.trim(s)
        if s in @scopes, do: s, else: "all"

      _ ->
        "all"
    end
  end

  @spec valid_scope?(String.t()) :: boolean()
  def valid_scope?(scope) when is_binary(scope), do: scope in @scopes
  def valid_scope?(_), do: false

  @doc "Extract a single cookie value from a Cookie header string."
  @spec extract_cookie(String.t(), String.t()) :: String.t() | nil
  def extract_cookie(cookie_str, key) when is_binary(cookie_str) and is_binary(key) do
    cookie_str
    |> String.split(";")
    |> Enum.map(&String.trim/1)
    |> Enum.find_value(fn pair ->
      case String.split(pair, "=", parts: 2) do
        [^key, value] when value != "" -> value
        _ -> nil
      end
    end)
  end

  @spec zsxq_access_token_from_header(String.t()) :: String.t() | nil
  def zsxq_access_token_from_header(header) when is_binary(header),
    do: extract_cookie(header, "zsxq_access_token")

  def zsxq_access_token_from_header(_), do: nil

  defp full_cookie do
    case app_get(:cookie) || System.get_env("EARSS_ZSXQ_COOKIE") do
      nil -> nil
      "" -> nil
      s when is_binary(s) -> String.trim(s)
      _ -> nil
    end
  end

  defp parse_pos_int(nil, default), do: default
  defp parse_pos_int(n, _default) when is_integer(n) and n > 0, do: n

  defp parse_pos_int(s, default) when is_binary(s) do
    case Integer.parse(String.trim(s)) do
      {n, ""} when n > 0 -> n
      _ -> default
    end
  end

  defp parse_pos_int(_, default), do: default

  defp trim_env(nil), do: nil
  defp trim_env(""), do: nil
  defp trim_env(s) when is_binary(s), do: String.trim(s)
  defp trim_env(_), do: nil

  defp present?(s), do: is_binary(s) and String.trim(s) != ""

  defp app_get(key), do: Application.get_env(:earss_source_zsxq, key)
end
