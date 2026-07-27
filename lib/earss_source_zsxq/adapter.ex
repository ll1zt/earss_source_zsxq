defmodule EarssSourceZsxq.Adapter do
  @moduledoc """
  Earss source adapter for 知识星球 group topics.

  ## Routes

    * `earss://zsxq/group/:group_id` — latest (`scope=all`)
    * `earss://zsxq/group/:group_id/:scope` — digests | by_owner | questions | tasks | all

  Auth: static `EARSS_ZSXQ_ACCESS_TOKEN` / `EARSS_ZSXQ_COOKIE`, or CookieCloud
  (`EARSS_ZSXQ_COOKIE_CLOUD_*`). See package README.
  """

  @behaviour Earss.Source.Adapter

  alias Earss.Source.Adapter
  alias Earss.Source.Politeness
  alias EarssSourceZsxq.Client
  alias EarssSourceZsxq.Config
  alias EarssSourceZsxq.Topics

  @impl true
  def id, do: "zsxq"

  @impl true
  def adapter_api, do: Adapter.api_version()

  @impl true
  def routes do
    [
      %{
        path: "group/:group_id",
        description: "知识星球 · 星球最新帖子",
        example: "earss://zsxq/group/88855458825252",
        params: [%{name: "group_id", required: true, example: "88855458825252"}]
      },
      %{
        path: "group/:group_id/:scope",
        description: "知识星球 · 栏目 all|digests|by_owner|questions|tasks",
        example: "earss://zsxq/group/88855458825252/digests",
        params: [
          %{name: "group_id", required: true, example: "88855458825252"},
          %{name: "scope", required: true, example: "digests"}
        ]
      }
    ]
  end

  # —— resolve ——

  @impl true
  def resolve("earss://zsxq/group/" <> rest) do
    rest =
      rest
      |> String.split("?")
      |> List.first()
      |> to_string()
      |> String.trim()
      |> String.trim_trailing("/")

    case String.split(rest, "/", trim: true) do
      [group_id] ->
        finalize_resolve(group_id, "all")

      [group_id, scope] ->
        finalize_resolve(group_id, scope)

      _ ->
        {:error, :unknown_route}
    end
  end

  def resolve(_), do: {:error, :unknown_route}

  defp finalize_resolve(group_id, scope) do
    group_id = String.trim(group_id)
    scope = String.trim(scope)

    cond do
      not valid_group_id?(group_id) ->
        {:error, :invalid_group_id}

      not Config.valid_scope?(scope) ->
        {:error, :invalid_scope}

      true ->
        source_url =
          if scope == "all" do
            "earss://zsxq/group/#{group_id}"
          else
            "earss://zsxq/group/#{group_id}/#{scope}"
          end

        intervals = Politeness.default_plugin_intervals()

        # Slightly more conservative defaults for authenticated scrapes
        intervals = %{
          intervals
          | min_refresh_interval: max(intervals.min_refresh_interval, 60),
            default_refresh_interval: max(intervals.default_refresh_interval, 120)
        }

        {:ok,
         Map.merge(
           %{
             source_url: source_url,
             title: "知识星球 · #{group_id}" <> if(scope == "all", do: "", else: " (#{scope})"),
             meta: %{group_id: group_id, scope: scope}
           },
           intervals
         )}
    end
  end

  defp valid_group_id?(id) when is_binary(id) do
    # Numeric group ids from wx.zsxq.com URLs (allow long ids)
    String.match?(id, ~r/^\d{3,32}$/)
  end

  defp valid_group_id?(_), do: false

  # —— fetch ——

  @impl true
  def fetch(feed, opts \\ []) do
    force? = Keyword.get(opts, :force, false)

    with {:ok, %{group_id: group_id, scope: scope}} <- route_from_feed(feed),
         :ok <- ensure_token(),
         {:ok, group} <- Client.fetch_group(group_id),
         {:ok, topics} <- Client.fetch_group_topics(group_id, scope, Config.limit()) do
      %{feed: feed_meta, entries: entries} =
        Topics.build(group, topics, group_id: group_id, scope: scope)

      hash = content_hash(entries)
      prev = field(feed, :last_fetched_content_hash)

      if not force? and is_binary(hash) and hash == prev do
        {:ok, :not_modified}
      else
        {:ok,
         %{
           feed: feed_meta,
           entries: entries,
           feed_type: "plugin",
           content_hash: hash
         }}
      end
    end
  end

  defp ensure_token do
    if Config.cookie_header() do
      :ok
    else
      {:error, :missing_access_token}
    end
  end

  defp route_from_feed(feed) do
    link = field(feed, :link) || ""

    case resolve(link) do
      {:ok, %{meta: %{group_id: gid, scope: scope}}} ->
        {:ok, %{group_id: gid, scope: scope}}

      {:error, _} = err ->
        err

      _ ->
        {:error, :unknown_route}
    end
  end

  defp field(map, key) when is_map(map) or is_struct(map) do
    Map.get(map, key) || Map.get(map, Atom.to_string(key))
  end

  defp content_hash(entries) when is_list(entries) do
    payload =
      entries
      |> Enum.map(fn e ->
        "#{e[:guid] || e["guid"]}|#{e[:title] || e["title"]}|#{inspect(e[:published_at])}"
      end)
      |> Enum.join("\n")

    :crypto.hash(:sha256, payload) |> Base.encode16(case: :lower)
  end
end
