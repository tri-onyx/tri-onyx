defmodule TriOnyx.BCP.ChannelTest do
  # Registers agents with the application-wide TriggerRouter/AgentSupervisor —
  # must not run async.
  use ExUnit.Case, async: false

  alias TriOnyx.AgentDefinition
  alias TriOnyx.AgentSupervisor
  alias TriOnyx.BCP.Channel
  alias TriOnyx.TriggerRouter

  # Stands in for the reader's AgentSession: answers the lookup done by
  # AgentSupervisor.find_session/1 and reports delivered queries to the test.
  defmodule FakeReaderSession do
    use GenServer

    def start_link({name, test_pid}), do: GenServer.start_link(__MODULE__, {name, test_pid})

    @impl true
    def init(state), do: {:ok, state}

    @impl true
    def handle_call(:get_status, _from, {name, _} = state) do
      {:reply, %{definition: %{name: name}, session_key: nil}, state}
    end

    def handle_call({:bcp_query, id, category, from_agent, spec}, _from, {_, test_pid} = state) do
      send(test_pid, {:delivered, id, category, from_agent, spec})
      {:reply, :ok, state}
    end
  end

  setup do
    suffix = System.unique_integer([:positive])
    controller = "bcp-controller-#{suffix}"
    reader = "bcp-reader-#{suffix}"
    rate = %{limit: 10, window_ms: 60_000}

    channel = %{
      peer: reader,
      role: :controller,
      max_category: 1,
      rates: %{cat1: rate, cat2: :denied, cat3: :denied},
      subscriptions: []
    }

    register(controller, [channel])
    register(reader, [])

    {:ok, session} =
      DynamicSupervisor.start_child(AgentSupervisor, %{
        id: FakeReaderSession,
        start: {FakeReaderSession, :start_link, [{reader, self()}]},
        restart: :temporary
      })

    on_exit(fn ->
      DynamicSupervisor.terminate_child(AgentSupervisor, session)
      TriggerRouter.unregister_agent(controller)
      TriggerRouter.unregister_agent(reader)
    end)

    %{controller: controller, reader: reader, id: "query-#{suffix}"}
  end

  defp register(name, bcp_channels) do
    :ok =
      TriggerRouter.register_agent(%AgentDefinition{
        name: name,
        tools: ["Read"],
        system_prompt: "test",
        bcp_channels: bcp_channels
      })
  end

  # Mirrors AgentSession: the agent's string-keyed JSON spec merged with the
  # attributes the gateway sets itself.
  defp send_query(ctx, category, agent_spec) do
    spec = Map.merge(agent_spec, %{category: category, session_id: "s1", id: ctx.id})
    result = Channel.send_query(ctx.controller, ctx.reader, spec)
    Channel.pop_query(ctx.id)
    result
  end

  @fields [%{"name" => "urgent", "type" => "boolean"}]

  describe "send_query/3" do
    test "delivers a well-formed query to the reader", ctx do
      assert {:ok, query} = send_query(ctx, 1, %{"fields" => @fields, "context" => "inbox"})

      assert query.context == "inbox"
      assert_received {:delivered, id, 1, from, %{"fields" => [%{name: "urgent"}]}}
      assert id == ctx.id
      assert from == ctx.controller
    end

    test "rejects a category the channel denies", ctx do
      assert {:error, {:category_denied, 3}} =
               send_query(ctx, 3, %{"directive" => "Summarize", "max_words" => 500})
    end

    test "a category inside the agent's spec cannot bypass the channel's category gate", ctx do
      result =
        send_query(ctx, 1, %{
          "category" => 3,
          "directive" => "Summarize",
          "max_words" => 500
        })

      assert match?({:error, {:invalid_query_spec, _}}, result),
             "a denied Cat-3 query must not pass by claiming Cat-1, got: #{inspect(result)}"

      refute_received {:delivered, _, _, _, _}
    end

    test "the agent's spec cannot forge the query's sender, reader or ids", ctx do
      assert {:ok, query} =
               send_query(ctx, 1, %{
                 "fields" => @fields,
                 "from" => "victim",
                 "to" => "other-reader",
                 "id" => "forged-id",
                 "session_id" => "forged-session"
               })

      # `from` decides which agent the taint-neutral response is delivered to.
      assert query.from == ctx.controller,
             "sender must be the querying agent, got: #{inspect(query.from)}"

      assert query.to == ctx.reader
      assert query.id == ctx.id
      assert query.session_id == "s1"
      assert_received {:delivered, _, 1, from, _}
      assert from == ctx.controller
    end
  end
end
