defmodule EarssSourceZsxq.TopicsTest do
  use ExUnit.Case, async: true

  alias EarssSourceZsxq.Topics

  setup do
    path = Path.join(__DIR__, "fixtures/group_topics.json")
    %{"resp_data" => %{"topics" => topics}} = path |> File.read!() |> Jason.decode!()
    group = %{"group_id" => 88_855_458_825_252, "name" => "示例星球", "description" => "简介"}
    %{topics: topics, group: group}
  end

  test "build feed meta and four entry types", %{topics: topics, group: group} do
    %{feed: feed, entries: entries} =
      Topics.build(group, topics, group_id: "88855458825252", scope: "all")

    assert feed.title == "知识星球 - 示例星球"
    assert feed.description == "简介"
    assert feed.site_url == "https://wx.zsxq.com/dweb2/index/group/88855458825252"

    assert length(entries) == 4

    talk = Enum.find(entries, &(&1.guid == "zsxq-topic-1001"))
    assert talk.title == "第一行标题"
    assert talk.link == "https://wx.zsxq.com/topic/1001"
    assert talk.content =~ "第二段内容"
    assert talk.content =~ ~s(<a href="https://example.com">示例</a>)
    assert talk.content =~ "<span>#话题#</span>"
    assert talk.content =~ "img.example.com/o1.jpg"
    assert talk.published_at

    qa = Enum.find(entries, &(&1.guid == "zsxq-topic-1002"))
    assert qa.title == "这是一个问题？"
    assert qa.content =~ "提问者 提问"
    assert qa.content =~ "星主 回答"
    assert qa.author == "星主"

    task = Enum.find(entries, &(&1.guid == "zsxq-topic-1003"))
    assert task.title == "完成作业一"

    sol = Enum.find(entries, &(&1.guid == "zsxq-topic-1004"))
    assert sol.title == "我的作业提交"
  end

  test "scope suffix on feed title", %{topics: topics, group: group} do
    %{feed: feed} = Topics.build(group, topics, group_id: "1", scope: "digests")
    assert feed.title == "知识星球 - 示例星球 (digests)"
  end
end
