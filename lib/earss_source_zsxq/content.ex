defmodule EarssSourceZsxq.Content do
  @moduledoc """
  Port of RSSHub `lib/routes/zsxq/utils.ts` `parseTopicContent/2`.

  Turns zsxq pseudo-tags and images into simple HTML for entry `content`.
  """

  @doc """
  Render topic body text + optional image list to HTML.

  * newlines → `<br>`
  * `<e type="web" ... />` → anchor
  * `<e type="hashtag" ... />` → span
  * images → `<img src=...>` (original → large → thumbnail)
  """
  @spec render(String.t() | nil, list() | nil) :: String.t()
  def render(text, images \\ [])

  def render(text, images) do
    body =
      text
      |> to_string_or_empty()
      |> String.replace("\n", "<br>")
      |> replace_web_tags()
      |> replace_hashtag_tags()

    imgs = images_html(images || [])

    case {body, imgs} do
      {"", ""} -> ""
      {b, ""} -> b
      {"", i} -> i
      {b, i} -> b <> i
    end
  end

  defp to_string_or_empty(nil), do: ""
  defp to_string_or_empty(s) when is_binary(s), do: s
  defp to_string_or_empty(other), do: to_string(other)

  # <e type="web" href="..." title="..." style="..." />
  defp replace_web_tags(text) do
    Regex.replace(
      ~r/<e type="web" href="(.*?)" title="(.*?)"(?: style=".*?")? \/>/s,
      text,
      fn _full, href, title ->
        h = decode_uri_component(href)
        t = decode_uri_component(title)
        ~s(<a href="#{escape_attr(h)}">#{escape_text(t)}</a>)
      end
    )
  end

  # <e type="hashtag" ... title="..." />
  defp replace_hashtag_tags(text) do
    Regex.replace(
      ~r/<e type="hashtag"[^>]*?title="(.*?)" \/>/s,
      text,
      fn _full, title ->
        t = decode_uri_component(title)
        "<span>#{escape_text(t)}</span>"
      end
    )
  end

  defp images_html(images) when is_list(images) do
    images
    |> Enum.map(&image_url/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.map(fn url -> ~s(<br><img src="#{escape_attr(url)}">) end)
    |> Enum.join()
  end

  defp images_html(_), do: ""

  defp image_url(%{"original" => %{"url" => url}}) when is_binary(url) and url != "", do: url
  defp image_url(%{"large" => %{"url" => url}}) when is_binary(url) and url != "", do: url
  defp image_url(%{"thumbnail" => %{"url" => url}}) when is_binary(url) and url != "", do: url

  defp image_url(%{original: %{url: url}}) when is_binary(url) and url != "", do: url
  defp image_url(%{large: %{url: url}}) when is_binary(url) and url != "", do: url
  defp image_url(%{thumbnail: %{url: url}}) when is_binary(url) and url != "", do: url

  defp image_url(%{original: %{"url" => url}}) when is_binary(url) and url != "", do: url
  defp image_url(%{large: %{"url" => url}}) when is_binary(url) and url != "", do: url
  defp image_url(%{thumbnail: %{"url" => url}}) when is_binary(url) and url != "", do: url

  defp image_url(_), do: nil

  defp decode_uri_component(s) when is_binary(s) do
    case URI.decode(s) do
      decoded when is_binary(decoded) -> decoded
    end
  rescue
    _ -> s
  end

  defp decode_uri_component(other), do: to_string(other)

  defp escape_attr(s) do
    s
    |> to_string()
    |> String.replace("&", "&amp;")
    |> String.replace("\"", "&quot;")
    |> String.replace("<", "&lt;")
  end

  defp escape_text(s) do
    s
    |> to_string()
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
  end
end
