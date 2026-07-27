defmodule EarssSourceZsxq.ContentTest do
  use ExUnit.Case, async: true

  alias EarssSourceZsxq.Content

  test "newlines become br" do
    assert Content.render("a\nb") == "a<br>b"
  end

  test "web e-tag becomes anchor" do
    html =
      Content.render(
        ~s(go <e type="web" href="https%3A%2F%2Fexample.com%2Fx" title="Hello" style="" /> end)
      )

    assert html =~ ~s(<a href="https://example.com/x">Hello</a>)
    assert html =~ "go "
    assert html =~ " end"
  end

  test "hashtag e-tag becomes span" do
    html =
      Content.render(~s(tag <e type="hashtag" hid="1" title="%23topic%23" /> here))

    assert html =~ "<span>#topic#</span>"
  end

  test "images append with fallback original > large > thumbnail" do
    images = [
      %{
        "original" => %{"url" => "https://img.example/o.jpg"},
        "large" => %{"url" => "https://img.example/l.jpg"},
        "thumbnail" => %{"url" => "https://img.example/t.jpg"}
      },
      %{
        "large" => %{"url" => "https://img.example/only-large.jpg"}
      }
    ]

    html = Content.render("pic", images)
    assert html =~ "pic"
    assert html =~ ~s(src="https://img.example/o.jpg")
    assert html =~ ~s(src="https://img.example/only-large.jpg")
    refute html =~ "only-large.jpg\"><br><img src=\"https://img.example/o"
  end

  test "nil text and empty images" do
    assert Content.render(nil, []) == ""
    assert Content.render(nil, nil) == ""
  end
end
