defmodule EarssSourceZsxq.ClientTest do
  use ExUnit.Case, async: false

  alias EarssSourceZsxq.Client
  alias EarssSourceZsxq.Config
  alias EarssSourceZsxq.CookieCloud

  setup do
    bypass = Bypass.open()
    base = "http://127.0.0.1:#{bypass.port}"
    Application.put_env(:earss_source_zsxq, :api_base, base)
    System.put_env("EARSS_ZSXQ_ACCESS_TOKEN", "test-token")
    System.delete_env("ZSXQ_ACCESS_TOKEN")
    System.delete_env("EARSS_ZSXQ_COOKIE")

    for k <- [
          "EARSS_ZSXQ_COOKIE_CLOUD_URL",
          "EARSS_ZSXQ_COOKIE_CLOUD_UUID",
          "EARSS_ZSXQ_COOKIE_CLOUD_TOKEN"
        ] do
      System.delete_env(k)
    end

    Application.delete_env(:earss_source_zsxq, :access_token)
    Application.delete_env(:earss_source_zsxq, :cookie)
    CookieCloud.invalidate()

    on_exit(fn ->
      Application.delete_env(:earss_source_zsxq, :api_base)
      Application.delete_env(:earss_source_zsxq, :access_token)
      Application.delete_env(:earss_source_zsxq, :cookie)
      System.delete_env("EARSS_ZSXQ_ACCESS_TOKEN")
      System.delete_env("ZSXQ_ACCESS_TOKEN")
      System.delete_env("EARSS_ZSXQ_COOKIE")

      for k <- [
            "EARSS_ZSXQ_COOKIE_CLOUD_URL",
            "EARSS_ZSXQ_COOKIE_CLOUD_UUID",
            "EARSS_ZSXQ_COOKIE_CLOUD_TOKEN"
          ] do
        System.delete_env(k)
      end

      CookieCloud.invalidate()
    end)

    %{bypass: bypass, base: base}
  end

  test "fetch_group returns group", %{bypass: bypass} do
    Bypass.expect_once(bypass, "GET", "/groups/123", fn conn ->
      assert Plug.Conn.get_req_header(conn, "cookie") == ["zsxq_access_token=test-token;"]

      body =
        Jason.encode!(%{
          "succeeded" => true,
          "resp_data" => %{"group" => %{"group_id" => 123, "name" => "G"}}
        })

      Plug.Conn.resp(conn, 200, body)
    end)

    assert {:ok, %{"name" => "G"}} = Client.fetch_group("123")
  end

  test "fetch_group_topics", %{bypass: bypass} do
    Bypass.expect_once(bypass, "GET", "/groups/123/topics", fn conn ->
      assert conn.query_string =~ "scope=all"
      assert conn.query_string =~ "count="

      body =
        Jason.encode!(%{
          "succeeded" => true,
          "resp_data" => %{"topics" => [%{"topic_id" => 1, "type" => "talk"}]}
        })

      Plug.Conn.resp(conn, 200, body)
    end)

    assert {:ok, [%{"topic_id" => 1}]} = Client.fetch_group_topics("123", "all", 20)
  end

  test "retries code 1059 then succeeds", %{bypass: bypass} do
    {:ok, agent} = Agent.start_link(fn -> 0 end)

    Bypass.expect(bypass, "GET", "/groups/9", fn conn ->
      n = Agent.get_and_update(agent, fn x -> {x, x + 1} end)

      body =
        if n < 2 do
          Jason.encode!(%{"succeeded" => false, "code" => 1059, "info" => "busy"})
        else
          Jason.encode!(%{
            "succeeded" => true,
            "resp_data" => %{"group" => %{"group_id" => 9, "name" => "ok"}}
          })
        end

      Plug.Conn.resp(conn, 200, body)
    end)

    assert {:ok, %{"name" => "ok"}} = Client.fetch_group("9")
    assert Agent.get(agent, & &1) == 3
  end

  test "api error", %{bypass: bypass} do
    Bypass.expect_once(bypass, "GET", "/groups/1", fn conn ->
      Plug.Conn.resp(
        conn,
        200,
        Jason.encode!(%{"succeeded" => false, "code" => 401, "info" => "auth"})
      )
    end)

    assert {:error, {:zsxq_api, 401, "auth"}} = Client.fetch_group("1")
  end

  test "missing token" do
    System.delete_env("EARSS_ZSXQ_ACCESS_TOKEN")
    System.delete_env("ZSXQ_ACCESS_TOKEN")
    System.delete_env("EARSS_ZSXQ_COOKIE")
    Application.delete_env(:earss_source_zsxq, :access_token)
    Application.delete_env(:earss_source_zsxq, :cookie)

    assert Config.cookie_header() == nil
    assert Config.cookie_source() == :none
    assert {:error, :missing_access_token} = Client.get_json("/groups/1")
  end

  test "uses cookie cloud raw cookies for API", %{bypass: api} do
    System.delete_env("EARSS_ZSXQ_ACCESS_TOKEN")
    cloud = Bypass.open()

    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_URL", "http://127.0.0.1:#{cloud.port}")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_UUID", "u1")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_TOKEN", "pw")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_FORMAT", "raw")

    Bypass.expect_once(cloud, "GET", "/get/u1", fn conn ->
      body =
        Jason.encode!([
          %{"name" => "zsxq_access_token", "value" => "cloud-tok", "domain" => ".zsxq.com"}
        ])

      Plug.Conn.resp(conn, 200, body)
    end)

    Bypass.expect_once(api, "GET", "/groups/55", fn conn ->
      assert Plug.Conn.get_req_header(conn, "cookie") == [
               "zsxq_access_token=cloud-tok"
             ]

      Plug.Conn.resp(
        conn,
        200,
        Jason.encode!(%{
          "succeeded" => true,
          "resp_data" => %{"group" => %{"group_id" => 55, "name" => "CloudG"}}
        })
      )
    end)

    assert Config.cookie_source() == :cookie_cloud
    assert {:ok, %{"name" => "CloudG"}} = Client.fetch_group("55")
  end
end
