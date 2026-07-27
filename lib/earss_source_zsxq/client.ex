defmodule EarssSourceZsxq.Client do
  @moduledoc """
  HTTP client for `https://api.zsxq.com/v2`.

  Cookie/token from `EarssSourceZsxq.Config` (static env **or** CookieCloud).
  Retries business code `1059` up to 3 times (RSSHub behaviour).
  On 401/403 with CookieCloud source, invalidates cache and retries once.
  """

  alias Earss.Source.Politeness
  alias EarssSourceZsxq.Config
  alias EarssSourceZsxq.CookieCloud

  @default_base "https://api.zsxq.com/v2"
  @max_1059_retries 3

  @doc "Override API base (tests). Default production host."
  @spec base_url() :: String.t()
  def base_url do
    case Application.get_env(:earss_source_zsxq, :api_base) do
      s when is_binary(s) and s != "" -> String.trim_trailing(s, "/")
      _ -> @default_base
    end
  end

  @doc "GET `/groups/:id` → group map inside resp_data."
  @spec fetch_group(String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def fetch_group(group_id, opts \\ []) when is_binary(group_id) do
    case get_json("/groups/#{group_id}", opts) do
      {:ok, %{"group" => group}} when is_map(group) -> {:ok, group}
      {:ok, %{group: group}} when is_map(group) -> {:ok, group}
      {:ok, other} when is_map(other) -> {:ok, other}
      {:error, _} = err -> err
    end
  end

  @doc "GET `/groups/:id/topics?scope=&count=` → list of topics."
  @spec fetch_group_topics(String.t(), String.t(), pos_integer(), keyword()) ::
          {:ok, [map()]} | {:error, term()}
  def fetch_group_topics(group_id, scope, count, opts \\ [])
      when is_binary(group_id) and is_binary(scope) and is_integer(count) do
    q = URI.encode_query(%{"scope" => scope, "count" => count})
    path = "/groups/#{group_id}/topics?#{q}"

    case get_json(path, opts) do
      {:ok, %{"topics" => topics}} when is_list(topics) -> {:ok, topics}
      {:ok, %{topics: topics}} when is_list(topics) -> {:ok, topics}
      {:ok, _} -> {:ok, []}
      {:error, _} = err -> err
    end
  end

  @doc """
  GET JSON under the API base. Path must start with `/`.

  Returns `resp_data` map on success.

  Options:

    * `:timeout` — ms
    * `:force_cookie_refresh` — bypass CookieCloud cache
  """
  @spec get_json(String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def get_json(path, opts \\ []) when is_binary(path) do
    force_cookie? = Keyword.get(opts, :force_cookie_refresh, false)

    with {:ok, cookie} <- resolve_cookie(force: force_cookie?) do
      do_get(path, cookie, opts, 0, cookie_retried?: force_cookie?)
    end
  end

  defp resolve_cookie(opts) do
    case Config.cookie_header(opts) do
      s when is_binary(s) and s != "" ->
        case Config.zsxq_access_token_from_header(s) do
          nil -> {:error, :missing_access_token}
          _ -> {:ok, s}
        end

      _ ->
        case Config.cookie_source() do
          :none ->
            {:error, :missing_access_token}

          :static ->
            {:error, :missing_access_token}

          :cookie_cloud ->
            case CookieCloud.fetch(opts) do
              {:ok, s} ->
                case Config.zsxq_access_token_from_header(s) do
                  nil -> {:error, :cookie_cloud_missing_zsxq_token}
                  _ -> {:ok, s}
                end

              {:error, reason} ->
                {:error, reason}
            end
        end
    end
  end

  defp do_get(path, cookie, opts, retry_count, cookie_retried?: cookie_retried?) do
    url = base_url() <> path
    timeout = Keyword.get(opts, :timeout, Config.http_timeout_ms())

    headers = [
      {"cookie", cookie},
      {"user-agent", Config.user_agent()},
      {"accept", "application/json, text/plain, */*"},
      {"referer", "https://wx.zsxq.com/"}
    ]

    case Req.get(url,
           headers: headers,
           receive_timeout: timeout,
           decode_body: true,
           redirect: true,
           # Business retries (1059) are handled in handle_body; avoid Req 5xx spam.
           retry: false
         ) do
      {:ok, %Req.Response{status: status, body: body}}
      when status in 200..299 ->
        handle_body(body, path, cookie, opts, retry_count, cookie_retried?: cookie_retried?)

      {:ok, %Req.Response{status: status}}
      when status in [401, 403] ->
        if not cookie_retried? and Config.cookie_source() == :cookie_cloud do
          CookieCloud.invalidate()

          with {:ok, cookie2} <- resolve_cookie(force: true) do
            do_get(path, cookie2, opts, retry_count, cookie_retried?: true)
          end
        else
          {:error, :unauthorized}
        end

      {:ok, %Req.Response{status: status, headers: resp_headers}}
      when status in [429, 503] ->
        secs = Politeness.retry_after_seconds(resp_headers)
        {:error, {:rate_limited, secs}}

      {:ok, %Req.Response{status: status}} ->
        {:error, {:http, status}}

      {:error, %Req.TransportError{reason: reason}} ->
        {:error, {:transport, reason}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp handle_body(body, path, cookie, opts, retry_count, cookie_retried?: cookie_retried?) do
    data = ensure_map(body)

    case data do
      %{"succeeded" => true, "resp_data" => resp} when is_map(resp) ->
        {:ok, resp}

      %{"succeeded" => true, "resp_data" => resp} ->
        {:ok, %{"_raw" => resp}}

      %{"succeeded" => true} = m ->
        {:ok, Map.get(m, "resp_data") || %{}}

      %{"succeeded" => false, "code" => 1059} when retry_count < @max_1059_retries ->
        Process.sleep(150 * (retry_count + 1))
        do_get(path, cookie, opts, retry_count + 1, cookie_retried?: cookie_retried?)

      %{"succeeded" => false, "code" => code} = m ->
        info = Map.get(m, "info") || Map.get(m, "error")
        {:error, {:zsxq_api, code, info}}

      %{"code" => 1059} when retry_count < @max_1059_retries ->
        Process.sleep(150 * (retry_count + 1))
        do_get(path, cookie, opts, retry_count + 1, cookie_retried?: cookie_retried?)

      other when is_map(other) ->
        if Map.get(other, "succeeded") == false do
          {:error, {:zsxq_api, Map.get(other, "code"), Map.get(other, "info")}}
        else
          {:ok, other}
        end

      _ ->
        {:error, :invalid_response}
    end
  end

  defp ensure_map(body) when is_map(body), do: body

  defp ensure_map(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, map} when is_map(map) -> map
      _ -> %{}
    end
  end

  defp ensure_map(_), do: %{}
end
