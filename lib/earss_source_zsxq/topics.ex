defmodule EarssSourceZsxq.Topics do
  @moduledoc """
  Normalize zsxq API group + topics payloads into Earss adapter feed/entries.

  Port of RSSHub `generateTopicDataItem` + group handler feed meta.
  """

  alias EarssSourceZsxq.Content

  @doc """
  Build `%{feed: feed_meta, entries: [entry]}` from group info and topics list.

  Accepts string-key maps (Jason) or atom-key maps.
  """
  @spec build(map(), list(), keyword()) :: %{feed: map(), entries: [map()]}
  def build(group, topics, opts \\ []) when is_list(topics) do
    group_id = opts[:group_id] || dig(group, ["group_id"]) || dig(group, ["group", "group_id"])
    scope = opts[:scope] || "all"
    name = dig(group, ["name"]) || dig(group, ["group", "name"]) || to_string(group_id)
    description = dig(group, ["description"]) || dig(group, ["group", "description"])
    site_url = "https://wx.zsxq.com/dweb2/index/group/#{group_id}"

    title =
      case scope do
        "all" -> "知识星球 - #{name}"
        s -> "知识星球 - #{name} (#{s})"
      end

    feed = %{
      title: title,
      description: description,
      site_url: site_url
    }

    entries =
      topics
      |> Enum.map(&topic_to_entry/1)
      |> Enum.reject(&is_nil/1)

    %{feed: feed, entries: entries}
  end

  @doc false
  def topic_to_entry(topic) when is_map(topic) do
    type = dig(topic, ["type"])
    topic_id = dig(topic, ["topic_id"])

    if is_nil(topic_id) do
      nil
    else
      {title, content, author} = render_by_type(type, topic)
      explicit_title = dig(topic, ["title"])

      %{
        guid: "zsxq-topic-#{topic_id}",
        link: "https://wx.zsxq.com/topic/#{topic_id}",
        title: pick_title(explicit_title, title),
        content: content,
        author: author,
        published_at: parse_time(dig(topic, ["create_time"]))
      }
    end
  end

  def topic_to_entry(_), do: nil

  defp render_by_type("talk", topic) do
    text = dig(topic, ["talk", "text"])
    images = dig(topic, ["talk", "images"]) || []
    title = first_line(text) || "文章"
    {title, Content.render(text, images), nil}
  end

  defp render_by_type("q&a", topic) do
    q_text = dig(topic, ["question", "text"])
    q_images = dig(topic, ["question", "images"]) || []
    q_owner = dig(topic, ["question", "owner", "name"]) || "匿名用户"
    answered? = dig(topic, ["answered"]) in [true, "true"]

    title = first_line(q_text) || "问答"
    q_html = Content.render(q_text, q_images)
    body = "<blockquote>#{escape_text(to_string(q_owner))} 提问：#{q_html}</blockquote>"

    body =
      if answered? do
        a_owner = dig(topic, ["answer", "owner", "name"]) || "回答者"
        a_text = dig(topic, ["answer", "text"])
        a_images = dig(topic, ["answer", "images"]) || []
        a_html = Content.render(a_text, a_images)
        body <> "<br>" <> escape_text(to_string(a_owner)) <> " 回答：<br><br>" <> a_html
      else
        body
      end

    author = dig(topic, ["answer", "owner", "name"]) || q_owner
    {title, body, author}
  end

  defp render_by_type("task", topic) do
    text = dig(topic, ["task", "text"])
    images = dig(topic, ["task", "images"]) || []
    title = first_line(text) || "作业"
    {title, Content.render(text, images), nil}
  end

  defp render_by_type("solution", topic) do
    text = dig(topic, ["solution", "text"])
    images = dig(topic, ["solution", "images"]) || []
    title = first_line(text) || "写作业"
    {title, Content.render(text, images), nil}
  end

  defp render_by_type(_other, topic) do
    # Unknown types: best-effort title from top-level title only
    title = dig(topic, ["title"]) || "动态"
    {title, "", nil}
  end

  defp pick_title(explicit, _fallback) when is_binary(explicit) and explicit != "", do: explicit
  defp pick_title(_, fallback) when is_binary(fallback), do: fallback
  defp pick_title(_, _), do: "动态"

  defp first_line(nil), do: nil

  defp first_line(text) when is_binary(text) do
    text
    |> String.split("\n", parts: 2)
    |> List.first()
    |> case do
      s when is_binary(s) and s != "" -> s
      _ -> nil
    end
  end

  defp first_line(_), do: nil

  defp parse_time(nil), do: nil

  defp parse_time(s) when is_binary(s) do
    s = String.trim(s)

    cond do
      match?({:ok, _, _}, DateTime.from_iso8601(s)) ->
        {:ok, dt, _} = DateTime.from_iso8601(s)
        DateTime.truncate(dt, :second)

      # Some APIs return without offset; try appending Z
      match?({:ok, _, _}, DateTime.from_iso8601(s <> "Z")) ->
        {:ok, dt, _} = DateTime.from_iso8601(s <> "Z")
        DateTime.truncate(dt, :second)

      true ->
        # RSSHub parseDate often accepts "2024-01-02T12:00:00.000+0800" etc.
        case Regex.run(
               ~r/^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2}):(\d{2})/,
               s
             ) do
          [_, y, m, d, hh, mm, ss] ->
            with {:ok, date} <-
                   Date.new(String.to_integer(y), String.to_integer(m), String.to_integer(d)),
                 {:ok, time} <-
                   Time.new(
                     String.to_integer(hh),
                     String.to_integer(mm),
                     String.to_integer(ss)
                   ),
                 {:ok, naive} <- NaiveDateTime.new(date, time),
                 {:ok, dt} <- DateTime.from_naive(naive, "Etc/UTC") do
              DateTime.truncate(dt, :second)
            else
              _ -> nil
            end

          _ ->
            nil
        end
    end
  rescue
    _ -> nil
  end

  defp parse_time(_), do: nil

  defp dig(map, path) when is_map(map) and is_list(path) do
    Enum.reduce_while(path, map, fn key, acc ->
      cond do
        not is_map(acc) ->
          {:halt, nil}

        Map.has_key?(acc, key) ->
          {:cont, Map.get(acc, key)}

        is_binary(key) and Map.has_key?(acc, String.to_atom(key)) ->
          {:cont, Map.get(acc, String.to_atom(key))}

        is_atom(key) and Map.has_key?(acc, Atom.to_string(key)) ->
          {:cont, Map.get(acc, Atom.to_string(key))}

        true ->
          {:halt, nil}
      end
    end)
  end

  defp dig(_, _), do: nil

  defp escape_text(s) do
    s
    |> to_string()
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
  end
end
