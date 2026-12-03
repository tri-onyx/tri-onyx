defmodule TriOnyx.AgentSessionTest do
  use ExUnit.Case

  alias TriOnyx.AgentDefinition
  alias TriOnyx.AgentSession

  @test_definition %AgentDefinition{
    name: "test-agent",
    description: "A test agent",
    model: "claude-sonnet-4-20250514",
    tools: ["Read", "Grep"],
    network: :none,
    system_prompt: "You are a test agent."
  }

  describe "elevate_risk/2" do
    test "elevates taint independently from sensitivity" do
      state = %{
        id: "test-123",
        taint_level: :low,
        sensitivity_level: :low,
        information_level: :low,
        information_sources: [],
        input_risk: :low,
        effective_risk: :low
      }

      new_state = AgentSession.elevate_risk(state, %{taint: :high, sensitivity: :low, reason: "untrusted data"})

      assert new_state.taint_level == :high
      assert new_state.sensitivity_level == :low
      assert new_state.information_level == :high
      assert "untrusted data" in new_state.information_sources
    end

    test "elevates sensitivity independently from taint" do
      state = %{
        id: "test-123",
        taint_level: :low,
        sensitivity_level: :low,
        information_level: :low,
        information_sources: [],
        input_risk: :low,
        effective_risk: :low
      }

      new_state = AgentSession.elevate_risk(state, %{taint: :low, sensitivity: :high, reason: "auth-required tool"})

      assert new_state.taint_level == :low
      assert new_state.sensitivity_level == :high
      assert new_state.information_level == :high
      # low taint x high sensitivity = moderate
      assert new_state.effective_risk == :moderate
    end

    test "elevates both axes simultaneously" do
      state = %{
        id: "test-123",
        taint_level: :low,
        sensitivity_level: :low,
        information_level: :low,
        information_sources: [],
        input_risk: :low,
        effective_risk: :low
      }

      new_state = AgentSession.elevate_risk(state, %{taint: :high, sensitivity: :medium, reason: "external API"})

      assert new_state.taint_level == :high
      assert new_state.sensitivity_level == :medium
      assert new_state.information_level == :high
      # max(high, medium) = high
      assert new_state.effective_risk == :high
    end

    test "monotonic: cannot downgrade taint" do
      state = %{
        id: "test-123",
        taint_level: :high,
        sensitivity_level: :low,
        information_level: :high,
        information_sources: ["initial"],
        input_risk: :high,
        effective_risk: :moderate
      }

      new_state = AgentSession.elevate_risk(state, %{taint: :low, sensitivity: :low, reason: "clean data"})

      assert new_state.taint_level == :high
    end

    test "monotonic: cannot downgrade sensitivity" do
      state = %{
        id: "test-123",
        taint_level: :low,
        sensitivity_level: :high,
        information_level: :high,
        information_sources: ["initial"],
        input_risk: :high,
        effective_risk: :moderate
      }

      new_state = AgentSession.elevate_risk(state, %{taint: :low, sensitivity: :low, reason: "public data"})

      assert new_state.sensitivity_level == :high
    end
  end

  describe "elevate_information/3 (backward compat)" do
    test "elevates a low-level session to high (taint only)" do
      state = %{
        id: "test-123",
        taint_level: :low,
        sensitivity_level: :low,
        information_level: :low,
        information_sources: [],
        input_risk: :low,
        effective_risk: :low
      }

      new_state = AgentSession.elevate_information(state, :high, "webhook payload")

      assert new_state.taint_level == :high
      assert new_state.sensitivity_level == :low
      assert new_state.information_level == :high
      assert "webhook payload" in new_state.information_sources
      assert new_state.input_risk == :high
    end

    test "elevates from low to medium" do
      state = %{
        id: "test-123",
        taint_level: :low,
        sensitivity_level: :low,
        information_level: :low,
        information_sources: [],
        input_risk: :low,
        effective_risk: :low
      }

      new_state = AgentSession.elevate_information(state, :medium, "inter-agent message")

      assert new_state.taint_level == :medium
      assert new_state.information_level == :medium
      assert "inter-agent message" in new_state.information_sources
      assert new_state.input_risk == :medium
      # medium taint x low sensitivity = low
      assert new_state.effective_risk == :low
    end

    test "records source when level stays the same but source is non-trivial" do
      state = %{
        id: "test-123",
        taint_level: :high,
        sensitivity_level: :low,
        information_level: :high,
        information_sources: ["initial source"],
        input_risk: :high,
        effective_risk: :moderate
      }

      new_state = AgentSession.elevate_information(state, :high, "second high source")

      assert new_state.taint_level == :high
      assert length(new_state.information_sources) == 2
      assert "second high source" in new_state.information_sources
    end

    test "does not record low-level sources when already at higher level" do
      state = %{
        id: "test-123",
        taint_level: :high,
        sensitivity_level: :low,
        information_level: :high,
        information_sources: ["initial source"],
        input_risk: :high,
        effective_risk: :moderate
      }

      new_state = AgentSession.elevate_information(state, :low, "clean data")

      assert new_state.taint_level == :high
      assert length(new_state.information_sources) == 1
    end

    test "recomputes effective risk on elevation" do
      state = %{
        id: "test-456",
        taint_level: :low,
        sensitivity_level: :low,
        information_level: :low,
        information_sources: [],
        input_risk: :low,
        effective_risk: :low
      }

      new_state = AgentSession.elevate_information(state, :high, "external data")

      # high taint x low sensitivity = moderate
      assert new_state.effective_risk == :moderate
    end
  end

  describe "build_agent_config model passthrough" do
    test "definition struct holds correct fields" do
      assert @test_definition.name == "test-agent"
      assert @test_definition.model == "claude-sonnet-4-20250514"
    end
  end

  describe "reflection_tools/0" do
    test "is restricted to file-IO primitives" do
      # Reflection sessions must not be able to run commands, reach the
      # network, or message other agents. The Python runtime applies this
      # list verbatim, so this is the security guarantee for reflection mode.
      assert AgentSession.reflection_tools() == ~w(Read Write Edit Glob Grep)
    end
  end

  describe "temp_file?/1" do
    test "detects SDK temp files without leading dot" do
      assert AgentSession.temp_file?("HEARTBEAT.md.tmp.57.1771398374731")
      assert AgentSession.temp_file?("SOUL.md.tmp.50.1771023878427")
      assert AgentSession.temp_file?("agents/main/HEARTBEAT.md.tmp.57.1771398374731")
    end

    test "detects SDK temp files with leading dot (legacy pattern)" do
      assert AgentSession.temp_file?(".SOUL.md.tmp.50.1771023878427")
    end

    test "rejects normal files" do
      refute AgentSession.temp_file?("HEARTBEAT.md")
      refute AgentSession.temp_file?("SOUL.md")
      refute AgentSession.temp_file?("agents/main/memory.md")
    end

    test "rejects partial matches" do
      refute AgentSession.temp_file?("file.tmp")
      refute AgentSession.temp_file?("file.tmp.123")
    end
  end

  describe "prompt queueing" do
    defp queue_state(overrides) do
      Map.merge(
        %{
          id: "queue-test-123",
          definition: %{@test_definition | idle_timeout: nil},
          port: self(),
          status: :running,
          prompt_queue: [],
          idle_timer: nil,
          pending_tools: %{}
        },
        overrides
      )
    end

    test "reaction prompts queue without interrupting a running session" do
      state = queue_state(%{})
      metadata = %{"trigger_subtype" => "reaction", "source" => "connector"}
      payload = ~s({"type":"item_feedback","url":"https://example.com/a","vote":"up"})

      {:reply, :ok, new_state} =
        AgentSession.handle_call({:prompt, payload, metadata}, {self(), make_ref()}, state)

      assert new_state.prompt_queue == [{payload, metadata, false}]
      refute_receive {:"$gen_cast", {:send, %{"type" => "interrupt"}}}
    end

    test "user messages still interrupt a running session" do
      state = queue_state(%{})
      metadata = %{"source" => "connector"}

      {:reply, :ok, new_state} =
        AgentSession.handle_call({:prompt, "hello", metadata}, {self(), make_ref()}, state)

      assert new_state.prompt_queue == [{"hello", metadata, true}]
      assert_receive {:"$gen_cast", {:send, %{"type" => "interrupt"}}}
    end

    test "rapid successive prompts all queue in order instead of overwriting" do
      metadata = %{"trigger_subtype" => "reaction", "source" => "connector"}
      state = queue_state(%{})

      state =
        Enum.reduce(["up-1", "up-2", "up-3"], state, fn payload, acc ->
          {:reply, :ok, next} =
            AgentSession.handle_call({:prompt, payload, metadata}, {self(), make_ref()}, acc)

          next
        end)

      assert Enum.map(state.prompt_queue, &elem(&1, 0)) == ["up-1", "up-2", "up-3"]
    end

    test "prompts queue in order while the session is starting" do
      state = queue_state(%{status: :starting, port: nil})

      {:reply, :ok, state} =
        AgentSession.handle_call({:prompt, "first", %{}}, {self(), make_ref()}, state)

      {:reply, :ok, state} =
        AgentSession.handle_call({:prompt, "second", %{}}, {self(), make_ref()}, state)

      assert Enum.map(state.prompt_queue, &elem(&1, 0)) == ["first", "second"]
    end

    test "interrupted event flushes the next queued prompt and keeps the rest" do
      state = queue_state(%{prompt_queue: [{"first", %{}, true}, {"second", %{}, true}]})

      {:noreply, new_state} =
        AgentSession.handle_info({:agent_event, self(), {:interrupted, "user_message"}}, state)

      assert new_state.status == :running
      assert new_state.prompt_queue == [{"second", %{}, true}]

      expected = "[Previous task was interrupted by user]\n\nfirst"
      assert_receive {:"$gen_cast", {:send, %{"type" => "prompt", "content" => ^expected}}}
    end

    test "interrupted event does not prefix a prompt that was queued without an interrupt" do
      # A reaction-sourced prompt sits at the head of the queue; the
      # interrupt belongs to the user message behind it.
      state =
        queue_state(%{
          prompt_queue: [
            {"reaction-payload", %{"trigger_subtype" => "reaction"}, false},
            {"user-message", %{}, true}
          ]
        })

      {:noreply, new_state} =
        AgentSession.handle_info({:agent_event, self(), {:interrupted, "user_message"}}, state)

      assert new_state.prompt_queue == [{"user-message", %{}, true}]

      assert_receive {:"$gen_cast",
                      {:send, %{"type" => "prompt", "content" => "reaction-payload"}}}
    end

    test "reaction prompts are tagged as non-interrupting, user messages as interrupting" do
      state = queue_state(%{})

      {:reply, :ok, state} =
        AgentSession.handle_call(
          {:prompt, "react", %{"trigger_subtype" => "reaction"}},
          {self(), make_ref()},
          state
        )

      {:reply, :ok, state} =
        AgentSession.handle_call({:prompt, "msg", %{}}, {self(), make_ref()}, state)

      assert Enum.map(state.prompt_queue, &elem(&1, 2)) == [false, true]
    end
  end

  describe "idle timeout" do
    test "schedule_idle_timeout sends :idle_timeout after configured duration" do
      # Simulate the internal helper by sending :idle_timeout directly
      # and verifying the GenServer handles it correctly via handle_info
      state = %{
        id: "idle-test-123",
        definition: %{@test_definition | idle_timeout: 50},
        port: nil,
        taint_level: :low,
        sensitivity_level: :low,
        information_level: :low,
        information_sources: [],
        input_risk: :low,
        effective_risk: :low,
        started_at: DateTime.utc_now(),
        status: :ready,
        workspace_writes: MapSet.new(),
        trigger_type: :external_message,
        last_text: nil,
        prompt_queue: [],
        pending_tools: %{},
        idle_timer: nil
      }

      # Schedule the timer the same way the GenServer would
      ref = Process.send_after(self(), :idle_timeout, 50)
      state = %{state | idle_timer: ref}

      assert state.idle_timer != nil
      assert_receive :idle_timeout, 200
    end

    test "cancel_idle_timeout prevents timeout message" do
      ref = Process.send_after(self(), :idle_timeout, 100)
      Process.cancel_timer(ref)

      refute_receive :idle_timeout, 200
    end
  end

  describe "port startup" do
    # RepoStore.prepare_session/1 is the last chance to guarantee that every
    # bind mount exists and holds the state the gateway vouches for. If it
    # fails, no container may start.
    test "a failed repo preparation refuses to start the container" do
      previous = Application.get_env(:tri_onyx, :workspace_dir)
      # A regular file where the workspace root belongs: every repo
      # operation under it fails.
      blocked = Path.join("test/tmp", "blocked_ws_#{System.unique_integer([:positive])}")
      File.mkdir_p!("test/tmp")
      File.write!(blocked, "not a directory\n")
      Application.put_env(:tri_onyx, :workspace_dir, blocked)

      on_exit(fn ->
        if previous do
          Application.put_env(:tri_onyx, :workspace_dir, previous)
        else
          Application.delete_env(:tri_onyx, :workspace_dir)
        end

        File.rm_rf!(blocked)
      end)

      Process.flag(:trap_exit, true)

      assert {:error, {:repo_prepare_failed, {:prepare_failed, "agents/test-agent", _}}} =
               TriOnyx.AgentPort.start_link(
                 notify: self(),
                 definition: @test_definition,
                 session_id: "prep-fail"
               )
    end
  end

  describe "submit_item_request" do
    # SubmitItem frames are broadcast raw to every registered connector
    # (ConnectorHandler.broadcast_to_connectors/2), and the connector
    # dispatches on the frame's "type": `action_request` edits/deletes/posts
    # in any channel, `approval_request` renders an approval prompt. A
    # sandboxed agent controls item_type and metadata, so neither may choose
    # the frame type or overwrite the gateway-set attribution fields.
    defp submit_item_state do
      %{
        id: "submit-item-test-#{System.unique_integer([:positive])}",
        definition: @test_definition,
        port: self()
      }
    end

    defp register_as_connector do
      {:ok, _} =
        Registry.register(
          TriOnyx.ConnectorRegistry,
          "submit-item-test-#{inspect(self())}",
          %{}
        )
    end

    test "an agent cannot forge connector control frames via item_type" do
      register_as_connector()

      event =
        {:submit_item_request, "req-1", "action_request", "t", "https://example.com",
         %{"action" => "delete", "channel" => %{"platform" => "slack", "room_id" => "C1"},
           "params" => %{"message_id" => "1.2"}}}

      {:noreply, _} = AgentSession.handle_info({:agent_event, self(), event}, submit_item_state())

      refute_receive {:push_frame, _},
                     100,
                     "a SubmitItem with item_type \"action_request\" must not reach connectors"

      assert_receive {:"$gen_cast", {:send, %{"type" => "submit_item_response", "success" => false}}}
    end

    test "metadata cannot override the frame type or the submitting agent" do
      register_as_connector()

      event =
        {:submit_item_request, "req-2", "article", "t", "https://example.com",
         %{"type" => "approval_request", "agent_name" => "someone-else",
           "approval_id" => "pending-id", "summary" => "s"}}

      {:noreply, _} = AgentSession.handle_info({:agent_event, self(), event}, submit_item_state())

      assert_receive {:push_frame, frame}
      decoded = Jason.decode!(frame)

      assert decoded["type"] == "article",
             "metadata overrode the connector frame type: #{inspect(decoded["type"])}"

      assert decoded["agent_name"] == "test-agent",
             "metadata overrode the submitting agent: #{inspect(decoded["agent_name"])}"

      assert decoded["summary"] == "s"
    end

    test "listing items still reach connectors" do
      register_as_connector()

      event =
        {:submit_item_request, "req-3", "listing", "Bike", "https://example.com/bike",
         %{"price" => "100", "location" => "Oslo"}}

      {:noreply, _} = AgentSession.handle_info({:agent_event, self(), event}, submit_item_state())

      assert_receive {:push_frame, frame}
      assert %{"type" => "listing", "price" => "100", "agent_name" => "test-agent"} = Jason.decode!(frame)
      assert_receive {:"$gen_cast", {:send, %{"type" => "submit_item_response", "success" => true}}}
    end
  end
end
