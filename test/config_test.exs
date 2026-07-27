defmodule EarssSourceZsxq.ConfigTest do
  use ExUnit.Case, async: false

  alias EarssSourceZsxq.Config

  setup do
    for k <- [
          "EARSS_ZSXQ_ACCESS_TOKEN",
          "ZSXQ_ACCESS_TOKEN",
          "EARSS_ZSXQ_COOKIE",
          "EARSS_ZSXQ_LIMIT",
          "EARSS_ZSXQ_DEFAULT_SCOPE",
          "EARSS_ZSXQ_HTTP_TIMEOUT_MS",
          "EARSS_ZSXQ_COOKIE_CLOUD_URL",
          "EARSS_ZSXQ_COOKIE_CLOUD_UUID",
          "EARSS_ZSXQ_COOKIE_CLOUD_TOKEN",
          "EARSS_ZSXQ_COOKIE_CLOUD_DOMAIN",
          "EARSS_ZSXQ_COOKIE_CLOUD_FORMAT"
        ] do
      System.delete_env(k)
    end

    Application.delete_env(:earss_source_zsxq, :access_token)
    Application.delete_env(:earss_source_zsxq, :cookie)
    Application.delete_env(:earss_source_zsxq, :limit)
    :ok
  end

  test "access_token prefers EARSS_ over ZSXQ_" do
    System.put_env("ZSXQ_ACCESS_TOKEN", "rsshub-style")
    assert Config.access_token() == "rsshub-style"

    System.put_env("EARSS_ZSXQ_ACCESS_TOKEN", "earss-style")
    assert Config.access_token() == "earss-style"
  end

  test "cookie_header from token" do
    System.put_env("EARSS_ZSXQ_ACCESS_TOKEN", "tok123")
    assert Config.cookie_header() == "zsxq_access_token=tok123;"
  end

  test "full cookie wins over token" do
    System.put_env("EARSS_ZSXQ_ACCESS_TOKEN", "tok")
    System.put_env("EARSS_ZSXQ_COOKIE", "zsxq_access_token=full; other=1")
    assert Config.cookie_header() == "zsxq_access_token=full; other=1"
  end

  test "limit clamps to 30" do
    System.put_env("EARSS_ZSXQ_LIMIT", "100")
    assert Config.limit() == 30

    System.put_env("EARSS_ZSXQ_LIMIT", "5")
    assert Config.limit() == 5
  end

  test "scopes whitelist" do
    assert Config.valid_scope?("all")
    assert Config.valid_scope?("by_owner")
    refute Config.valid_scope?("nope")
  end

  test "extract_cookie" do
    h = "zsxq_access_token=ABC; abtest_env=beta"
    assert Config.extract_cookie(h, "zsxq_access_token") == "ABC"
    assert Config.extract_cookie(h, "missing") == nil
  end

  test "cookie_cloud defaults" do
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_URL", "http://192.168.9.100:4000")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_UUID", "u")
    System.put_env("EARSS_ZSXQ_COOKIE_CLOUD_TOKEN", "t")

    assert Config.cookie_cloud_domain() == "zsxq.com"
    assert Config.cookie_cloud_format() == "raw"
    assert Config.cookie_source() == :cookie_cloud
  end
end
