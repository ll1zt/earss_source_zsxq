defmodule EarssSourceZsxq.CookieCloudTest do
  use ExUnit.Case, async: false

  alias EarssSourceZsxq.Config
  alias EarssSourceZsxq.CookieCloud

  @env_keys [
    "EARSS_ZSXQ_ACCESS_TOKEN",
    "ZSXQ_ACCESS_TOKEN",
    "EARSS_ZSXQ_COOKIE",
    "EARSS_ZSXQ_COOKIE_CLOUD_URL",
    "EARSS_ZSXQ_COOKIE_CLOUD_UUID",
    "EARSS_ZSXQ_COOKIE_CLOUD_TOKEN",
    "EARSS_ZSXQ_COOKIE_CLOUD_DOMAIN",
    "EARSS_ZSXQ_COOKIE_CLOUD_FORMAT",
    "EARSS_ZSXQ_COOKIE_CLOUD_CACHE_MS"
  ]

  setup do
    saved = Map.new(@env_keys, fn k -> {k, System.get_env(k)} end)
    Enum.each(@env_keys, &System.delete_env/1)

    for k <- [
          :access_token,
          :cookie,
          :cookie_cloud_url,
          :cookie_cloud_uuid,
          :cookie_cloud_token,
          :cookie_cloud_domain,
          :cookie_cloud_format
        ] do
      Application.delete_env(:earss_source_zsxq, k)
    end

    CookieCloud.invalidate()

    on_exit(fn ->
      Enum.each(saved, fn
        {k, nil} -> System.delete_env(k)
        {k, v} -> System.put_env(k, v)
      end)

      CookieCloud.invalidate()
    end)

    :ok
  end

  test "config missing pieces" do
    assert {:error, :cookie_cloud_not_configured} = CookieCloud.config()

    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_URL", "http://127.0.0.1:4000")
    assert {:error, :cookie_cloud_missing_uuid} = CookieCloud.config()

    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_UUID", "my-uuid")
    assert {:error, :cookie_cloud_missing_token} = CookieCloud.config()

    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_TOKEN", "secret")
    assert {:ok, conf} = CookieCloud.config()
    assert conf.domain == "zsxq.com"
    assert conf.format == "raw"
    assert conf.base == "http://127.0.0.1:4000"
  end

  test "static token takes priority over cookie cloud" do
    System.put_env("EARSS_ZSXQ_ACCESS_TOKEN", "static-tok")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_URL", "http://127.0.0.1:9")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_UUID", "u")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_TOKEN", "t")

    assert Config.cookie_source() == :static
    assert Config.cookie_header() == "zsxq_access_token=static-tok;"
  end

  test "cookie_source cookie_cloud when only cloud configured" do
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_URL", "http://127.0.0.1:4000")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_UUID", "u")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_TOKEN", "t")

    assert Config.cookie_source() == :cookie_cloud
  end

  test "normalize format=raw JSON array via Bypass" do
    bypass = Bypass.open()

    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_URL", "http://127.0.0.1:#{bypass.port}")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_UUID", "uuid-1")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_TOKEN", "pw")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_DOMAIN", "zsxq.com")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_FORMAT", "raw")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_CACHE_MS", "60000")

    raw =
      Jason.encode!([
        %{
          "domain" => ".zsxq.com",
          "name" => "zsxq_access_token",
          "value" => "AAAA-BBBB-CCCC",
          "path" => "/"
        },
        %{
          "domain" => ".zsxq.com",
          "name" => "abtest_env",
          "value" => "beta",
          "path" => "/"
        }
      ])

    Bypass.expect_once(bypass, "GET", "/get/uuid-1", fn conn ->
      assert Plug.Conn.get_req_header(conn, "authorization") == ["Bearer pw"]
      assert conn.query_string =~ "format=raw"
      assert conn.query_string =~ "domain=zsxq.com"

      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.resp(200, raw)
    end)

    assert {:ok, cookie} = CookieCloud.fetch()
    assert cookie =~ "zsxq_access_token=AAAA-BBBB-CCCC"
    assert cookie =~ "abtest_env=beta"
    assert Config.zsxq_access_token_from_header(cookie) == "AAAA-BBBB-CCCC"

    # cache hit — second fetch must not hit Bypass again
    assert {:ok, ^cookie} = CookieCloud.fetch()
  end

  test "normalize format=header body" do
    bypass = Bypass.open()

    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_URL", "http://127.0.0.1:#{bypass.port}")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_UUID", "uuid-h")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_TOKEN", "pw")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_FORMAT", "header")

    Bypass.expect_once(bypass, "GET", "/get/uuid-h", fn conn ->
      assert conn.query_string =~ "format=header"

      conn
      |> Plug.Conn.put_resp_content_type("text/plain")
      |> Plug.Conn.resp(200, "zsxq_access_token=from_header; abtest_env=beta")
    end)

    assert {:ok, cookie} = CookieCloud.fetch()
    assert cookie =~ "zsxq_access_token=from_header"
  end

  test "raw array without zsxq_access_token fails" do
    body =
      Jason.encode!([
        %{"name" => "abtest_env", "value" => "beta"}
      ])

    assert {:error, :cookie_cloud_missing_zsxq_token} = CookieCloud.normalize_body(body)
  end

  test "normalize_body raw array unit" do
    body =
      Jason.encode!([
        %{"name" => "zsxq_access_token", "value" => "TOK"},
        %{"name" => "x", "value" => "1"}
      ])

    assert {:ok, header} = CookieCloud.normalize_body(body)
    assert header == "zsxq_access_token=TOK; x=1"
  end
end
