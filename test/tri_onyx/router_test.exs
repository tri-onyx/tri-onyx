defmodule TriOnyx.RouterTest do
  use ExUnit.Case, async: false

  import Plug.Test
  import Plug.Conn

  alias TriOnyx.AgentDefinition
  alias TriOnyx.AgentSupervisor
  alias TriOnyx.Router
  alias TriOnyx.TriggerRouter

  @test_definition %AgentDefinition{
    name: "test-agent",
    description: "A test agent",
    model: "claude-sonnet-4-20250514",
    tools: ["Read", "Grep"],
    network: :none,
    repos_read: ["core"],
    system_prompt: "You are a test agent."
  }

  setup do
    # The application supervision tree may already have these running.
    # Use existing processes if available, otherwise start fresh.
    {sup_pid, sup_owned} = ensure_started(AgentSupervisor, fn ->
      AgentSupervisor.start_link(name: AgentSupervisor)
    end)

    {router_pid, router_owned} = ensure_started(TriggerRouter, fn ->
      TriggerRouter.start_link(definitions: [@test_definition])
    end)

    # Register the test definition if using an already-running router
    unless router_owned do
      TriggerRouter.register_agent(@test_definition)
    end

    on_exit(fn ->
      if router_owned, do: safe_stop(router_pid)
      if sup_owned, do: safe_stop(sup_pid)
    end)

    :ok
  end

  defp ensure_started(name, start_fn) do
    case Process.whereis(name) do
      nil ->
        {:ok, pid} = start_fn.()
        {pid, true}

      pid ->
        {pid, false}
    end
  end

  defp safe_stop(pid) do
    if Process.alive?(pid), do: GenServer.stop(pid)
  catch
    :exit, _ -> :ok
  end

  defp call_router(conn) do
    Router.call(conn, Router.init([]))
  end

  describe "GET /health" do
    test "returns 200 with status" do
      conn = conn(:get, "/health") |> call_router()

      assert conn.status == 200
      body = Jason.decode!(conn.resp_body)
      assert body["status"] == "ok"
      assert is_integer(body["active_sessions"])
    end
  end

  describe "GET /agents" do
    test "lists registered agents" do
      conn = conn(:get, "/agents") |> call_router()

      assert conn.status == 200
      body = Jason.decode!(conn.resp_body)
      assert is_list(body["agents"])
      assert length(body["agents"]) >= 1

      agent = Enum.find(body["agents"], &(&1["name"] == "test-agent"))
      assert agent, "expected test-agent in agents list"
      assert agent["status"] == "inactive"
    end
  end

  describe "GET /agents/:name" do
    test "returns agent detail for known agent" do
      conn = conn(:get, "/agents/test-agent") |> call_router()

      assert conn.status == 200
      body = Jason.decode!(conn.resp_body)
      assert body["name"] == "test-agent"
      assert body["tools"] == ["Read", "Grep"]
      assert body["repos_read"] == ["core"]
      assert body["status"] == "inactive"
    end

    test "returns 404 for unknown agent" do
      conn = conn(:get, "/agents/nonexistent") |> call_router()

      assert conn.status == 404
      body = Jason.decode!(conn.resp_body)
      assert body["error"] == "agent_not_found"
    end
  end

  describe "GET /agents/schema" do
    test "exposes the full risk model (levels, ordering, matrix, capability rule)" do
      conn = conn(:get, "/agents/schema") |> call_router()

      assert conn.status == 200
      body = Jason.decode!(conn.resp_body)

      model = body["risk_model"]
      assert is_map(model)
      assert is_list(model["risk_matrix"])

      # Taint/sensitivity level ordering sourced from InformationClassifier.
      expected_levels = Enum.map(TriOnyx.InformationClassifier.levels(), &to_string/1)
      assert model["levels"] == expected_levels
      assert model["levels"] == ["low", "medium", "high"]

      # Risk severity ordering sourced from RiskScorer.
      expected_risk_levels = Enum.map(TriOnyx.RiskScorer.risk_levels(), &to_string/1)
      assert model["risk_levels"] == expected_risk_levels
      assert model["risk_levels"] == ["low", "moderate", "high", "critical"]

      # 2D matrix is served under the model, matching RiskScorer.risk_matrix/0.
      assert length(model["risk_matrix"]) == map_size(TriOnyx.RiskScorer.risk_matrix())

      # Capability adjustment matches RiskScorer.capability_adjustment/0 exactly.
      cap = model["capability_adjustment"]
      assert is_map(cap)

      for {capability, mapping} <- TriOnyx.RiskScorer.capability_adjustment() do
        for {baseline, adjusted} <- mapping do
          assert cap[to_string(capability)][to_string(baseline)] == to_string(adjusted),
                 "capability_adjustment drift for #{capability}/#{baseline}"
        end
      end

      # Spot-check the documented rule, including the low-baseline exception:
      # high capability does NOT step a :low baseline up.
      assert cap["high"]["low"] == "low"
      assert cap["high"]["moderate"] == "high"
      assert cap["low"]["critical"] == "high"
      assert cap["medium"]["high"] == "high"
    end
  end

  describe "POST /webhooks/:agent_name" do
    test "rejects invalid JSON" do
      conn =
        conn(:post, "/webhooks/test-agent", "not json")
        |> put_req_header("content-type", "application/json")
        |> call_router()

      assert conn.status == 400
      body = Jason.decode!(conn.resp_body)
      assert body["error"] == "invalid_json"
    end

    test "returns 404 for unknown agent" do
      conn =
        conn(:post, "/webhooks/nonexistent", Jason.encode!(%{"event" => "test"}))
        |> put_req_header("content-type", "application/json")
        |> call_router()

      assert conn.status == 404
      body = Jason.decode!(conn.resp_body)
      assert body["error"] == "unknown_agent"
    end
  end

  describe "POST /messages" do
    test "rejects missing authorization" do
      payload = Jason.encode!(%{"agent" => "test-agent", "content" => "hello"})

      conn =
        conn(:post, "/messages", payload)
        |> put_req_header("content-type", "application/json")
        |> call_router()

      assert conn.status == 401
      body = Jason.decode!(conn.resp_body)
      assert body["error"] == "unauthorized"
    end

    test "rejects invalid JSON" do
      conn =
        conn(:post, "/messages", "not json")
        |> put_req_header("content-type", "application/json")
        |> put_req_header("authorization", "Bearer test-key")
        |> call_router()

      assert conn.status == 400
    end
  end

  describe "POST /agents/:name/stop" do
    test "returns 404 when no active session" do
      conn =
        conn(:post, "/agents/test-agent/stop", "")
        |> put_req_header("content-type", "application/json")
        |> call_router()

      assert conn.status == 404
      body = Jason.decode!(conn.resp_body)
      assert body["error"] == "no_active_session"
    end
  end

  describe "GET /agents/:name/definition" do
    test "frontmatter covers every schema field (drift guard)" do
      # The endpoint hand-builds the frontmatter map, so a field added to
      # AgentDefinition.schema/0 but forgotten there would be silently
      # stripped from the definition file on the next builder save. This
      # test turns that drift into a failure.
      agents_dir = TriOnyx.agents_dir()
      File.mkdir_p!(agents_dir)
      file_path = Path.join(agents_dir, "drift-guard-agent.md")

      File.write!(file_path, """
      ---
      name: drift-guard-agent
      tools: Read
      ---

      Drift guard fixture.
      """)

      on_exit(fn -> File.rm(file_path) end)

      conn = conn(:get, "/agents/drift-guard-agent/definition") |> call_router()
      assert conn.status == 200

      frontmatter = Jason.decode!(conn.resp_body)["frontmatter"]

      schema_keys = Enum.map(AgentDefinition.schema().fields, & &1.key)
      missing = Enum.reject(schema_keys, &Map.has_key?(frontmatter, &1))

      assert missing == [],
             "schema fields missing from /agents/:name/definition frontmatter " <>
               "(builder saves would strip them): #{inspect(missing)}"
    end
  end

  describe "POST /agents name validation" do
    test "rejects a traversal name instead of writing outside the agents dir" do
      payload =
        Jason.encode!(%{
          "name" => "../../etc/pwned",
          "tools" => ["Read"],
          "system_prompt" => "nope"
        })

      conn =
        conn(:post, "/agents", payload)
        |> put_req_header("content-type", "application/json")
        |> call_router()

      assert conn.status == 400
      body = Jason.decode!(conn.resp_body)
      assert body["error"] == "validation_failed"
      assert [%{"field" => "name"}] = body["details"]

      refute File.exists?(Path.join(TriOnyx.agents_dir(), "../../etc/pwned.md"))
    end
  end

  describe "GET /audio/:agent_name/:session_id/:audio_id" do
    test "rejects traversal in the agent name" do
      conn =
        conn(:get, "/audio/#{URI.encode("../../..", &(&1 != ?/))}/abc123/clip.ogg")
        |> call_router()

      assert conn.status == 400
    end

    test "rejects traversal in the session id" do
      conn =
        conn(:get, "/audio/test-agent/#{URI.encode("../../..", &(&1 != ?/))}/clip.ogg")
        |> call_router()

      assert conn.status == 400
    end

    test "accepts a well-formed path (404 when the file is absent)" do
      conn = conn(:get, "/audio/test-agent/abc123/clip.ogg") |> call_router()

      assert conn.status == 404
    end
  end

  describe "cross-origin requests" do
    # The gateway API is unauthenticated and published on host loopback
    # (127.0.0.1:4000), so the browser's same-origin policy is the only
    # thing keeping an arbitrary web page the operator visits from reading
    # session logs or driving agents/approvals through it.

    test "does not let an arbitrary web origin read API responses" do
      conn =
        conn(:get, "/agents")
        |> put_req_header("origin", "https://attacker.example")
        |> call_router()

      acao = get_resp_header(conn, "access-control-allow-origin")

      refute "*" in acao or "https://attacker.example" in acao,
             "a foreign origin must not be granted CORS read access to the " <>
               "unauthenticated gateway API, got access-control-allow-origin: #{inspect(acao)}"
    end

    test "refuses a CORS preflight from an arbitrary web origin" do
      conn =
        conn(:options, "/agents/test-agent/prompt")
        |> put_req_header("origin", "https://attacker.example")
        |> put_req_header("access-control-request-method", "POST")
        |> put_req_header("access-control-request-headers", "content-type")
        |> call_router()

      assert get_resp_header(conn, "access-control-allow-origin") == [],
             "preflight from a foreign origin must not be approved"
    end

    test "rejects state-changing simple requests from a foreign origin" do
      # A text/plain POST is a CORS "simple request": the browser sends it
      # without a preflight, so the server itself has to refuse it.
      conn =
        conn(:post, "/agents/test-agent/stop", "")
        |> put_req_header("origin", "https://attacker.example")
        |> put_req_header("content-type", "text/plain")
        |> call_router()

      assert conn.status == 403,
             "cross-site POST reached the route handler (status #{conn.status}); " <>
               "any web page could drive the unauthenticated API"
    end

    test "rejects requests from opaque (null) origins such as sandboxed pages" do
      conn =
        conn(:post, "/bcp/approvals/some-id/approve", "")
        |> put_req_header("origin", "null")
        |> call_router()

      assert conn.status == 403
    end

    test "still grants the dashboard origin access (SSE from the frontend)" do
      for origin <- ["http://localhost:8080", "http://127.0.0.1:8080"] do
        conn =
          conn(:get, "/health")
          |> put_req_header("origin", origin)
          |> call_router()

        assert conn.status == 200
        assert get_resp_header(conn, "access-control-allow-origin") == [origin]
      end
    end

    test "requests without an Origin header (server-side clients) are unaffected" do
      conn = conn(:post, "/agents/test-agent/stop", "") |> call_router()

      assert conn.status == 404
    end
  end

  describe "catch-all" do
    test "returns 404 for unknown routes" do
      conn = conn(:get, "/unknown") |> call_router()

      assert conn.status == 404
      body = Jason.decode!(conn.resp_body)
      assert body["error"] == "not_found"
    end
  end
end
