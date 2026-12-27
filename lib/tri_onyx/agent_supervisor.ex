defmodule TriOnyx.AgentSupervisor do
  @moduledoc """
  DynamicSupervisor managing agent session processes.

  Agent sessions are spawned at runtime in response to triggers and
  supervised with a `:temporary` restart strategy — crashed agents are
  not automatically restarted, since each session may carry unique state
  (taint, conversation context) that cannot be safely recovered.

  The supervisor provides operations for:
  - Starting agent sessions from definitions
  - Stopping sessions by name or pid
  - Listing active sessions with their status and risk scores
  """

  use DynamicSupervisor

  require Logger

  alias TriOnyx.AgentSession

  @doc """
  Starts the AgentSupervisor.
  """
  @spec start_link(keyword()) :: Supervisor.on_start()
  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    DynamicSupervisor.start_link(__MODULE__, opts, name: name)
  end

  @impl DynamicSupervisor
  def init(_opts) do
    DynamicSupervisor.init(strategy: :one_for_one)
  end

  @doc """
  Starts a new agent session under the supervisor.

  ## Options

  - `:definition` — (required) parsed `AgentDefinition` struct
  - `:trigger_type` — trigger type for risk inference (default: `:external_message`)
  - `:id` — session ID (auto-generated if omitted)

  Returns `{:ok, pid}` on success.
  """
  @spec start_session(GenServer.server(), keyword()) :: DynamicSupervisor.on_start_child()
  def start_session(supervisor \\ __MODULE__, opts) do
    definition = Keyword.fetch!(opts, :definition)

    child_spec = %{
      id: AgentSession,
      start: {AgentSession, :start_link, [opts]},
      restart: :temporary,
      shutdown: 10_000
    }

    case DynamicSupervisor.start_child(supervisor, child_spec) do
      {:ok, pid} = result ->
        Logger.info("Started agent session for '#{definition.name}' (pid=#{inspect(pid)})")
        result

      {:error, reason} = error ->
        Logger.error("Failed to start agent session for '#{definition.name}': #{inspect(reason)}")
        error
    end
  end

  @doc """
  Stops an agent session by pid.
  """
  @spec stop_session(GenServer.server(), pid(), String.t()) :: :ok | {:error, :not_found}
  def stop_session(supervisor \\ __MODULE__, pid, reason \\ "operator requested") do
    case DynamicSupervisor.terminate_child(supervisor, pid) do
      :ok ->
        Logger.info("Stopped agent session (pid=#{inspect(pid)}, reason=#{reason})")
        :ok

      {:error, :not_found} = error ->
        Logger.warning("Agent session not found: #{inspect(pid)}")
        error
    end
  end

  @doc """
  Lists all active agent sessions with their current status.

  Returns a list of maps containing session state.
  """
  @spec list_sessions(GenServer.server()) :: [AgentSession.t()]
  def list_sessions(supervisor \\ __MODULE__) do
    supervisor
    |> DynamicSupervisor.which_children()
    |> Enum.flat_map(fn
      {:undefined, pid, :worker, _modules} when is_pid(pid) ->
        try do
          [AgentSession.get_status(pid)]
        catch
          :exit, _ -> []
        end

      _ ->
        []
    end)
  end

  @doc """
  Finds an active session by agent name.

  When `session_key` is provided, matches on the session's stored key
  (e.g. `"concierge:abc123"`) so that multiple concurrent sessions for
  the same agent can be distinguished by external user/channel.

  Sessions with a `nil` stored key (e.g. started by heartbeat or cron)
  act as wildcards — they match any incoming `session_key`. This ensures
  that user messages are routed to an existing heartbeat session rather
  than spawning a duplicate. Exact key matches are preferred over wildcard
  matches.

  The wildcard joins a caller to a conversation that is not theirs, so
  untrusted senders must be looked up with `find_keyed_session/3` instead.

  Returns `{:ok, pid}` if found, `:error` if no session exists for that agent.
  """
  @spec find_session(GenServer.server(), String.t(), String.t() | nil) :: {:ok, pid()} | :error
  def find_session(supervisor \\ __MODULE__, agent_name, session_key \\ nil)
      when is_binary(agent_name) do
    children = DynamicSupervisor.which_children(supervisor)

    # Collect all sessions for this agent, categorized by key match type
    {exact_match, wildcard_match} =
      Enum.reduce(children, {nil, nil}, fn
        {:undefined, pid, :worker, _modules}, {exact, wild} when is_pid(pid) ->
          try do
            status = AgentSession.get_status(pid)

            if status.definition.name == agent_name do
              stored_key = Map.get(status, :session_key)

              cond do
                # Exact key match — highest priority
                session_key != nil and stored_key == session_key ->
                  {{:ok, pid}, wild}

                # Session has no key (heartbeat/cron) — wildcard match
                stored_key == nil ->
                  {exact, wild || {:ok, pid}}

                # No session_key requested — match any session
                session_key == nil ->
                  {exact, wild || {:ok, pid}}

                true ->
                  {exact, wild}
              end
            else
              {exact, wild}
            end
          catch
            :exit, _ -> {exact, wild}
          end

        _, acc ->
          acc
      end)

    # Prefer exact key match, fall back to wildcard (nil-key) session
    exact_match || wildcard_match || :error
  end

  @doc """
  Finds an active session by agent name and exact session key.

  Unlike `find_session/3`, sessions without a stored key never match.

  Returns `{:ok, pid}` if found, `:error` otherwise.
  """
  @spec find_keyed_session(GenServer.server(), String.t(), String.t()) :: {:ok, pid()} | :error
  def find_keyed_session(supervisor \\ __MODULE__, agent_name, session_key)
      when is_binary(agent_name) and is_binary(session_key) do
    supervisor
    |> DynamicSupervisor.which_children()
    |> Enum.find_value(:error, fn
      {:undefined, pid, :worker, _modules} when is_pid(pid) ->
        try do
          status = AgentSession.get_status(pid)

          if status.definition.name == agent_name and
               Map.get(status, :session_key) == session_key,
             do: {:ok, pid}
        catch
          :exit, _ -> nil
        end

      _ ->
        nil
    end)
  end

  @doc """
  Finds an active session by its session ID (not agent name).

  Returns `{:ok, pid}` if found, `:error` if no session with that ID exists.
  """
  @spec find_session_by_id(GenServer.server(), String.t()) :: {:ok, pid()} | :error
  def find_session_by_id(supervisor \\ __MODULE__, session_id) when is_binary(session_id) do
    supervisor
    |> DynamicSupervisor.which_children()
    |> Enum.reduce_while(:error, fn
      {:undefined, pid, :worker, _}, :error when is_pid(pid) ->
        try do
          status = AgentSession.get_status(pid)
          if status.id == session_id, do: {:halt, {:ok, pid}}, else: {:cont, :error}
        catch
          :exit, _ -> {:cont, :error}
        end

      _, acc ->
        {:cont, acc}
    end)
  end

  @doc """
  Returns the count of active sessions.
  """
  @spec count_sessions(GenServer.server()) :: non_neg_integer()
  def count_sessions(supervisor \\ __MODULE__) do
    %{active: active} = DynamicSupervisor.count_children(supervisor)
    active
  end
end
