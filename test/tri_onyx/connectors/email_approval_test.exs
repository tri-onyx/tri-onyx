defmodule TriOnyx.Connectors.EmailApprovalTest do
  # Not async: overrides the global :email and :workspace_dir config.
  use ExUnit.Case, async: false

  alias TriOnyx.AgentDefinition
  alias TriOnyx.AgentSession
  alias TriOnyx.BCP.ApprovalQueue
  alias TriOnyx.Workspace

  setup do
    workspace = Path.join("tmp", "test-email-approval-#{:erlang.unique_integer([:positive])}")
    {smtp_port, sink} = start_smtp_sink()

    # Nothing listens here, so the best-effort copy to the Sent folder fails fast.
    {:ok, closed} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, closed_port} = :inet.port(closed)
    :gen_tcp.close(closed)

    account = %{host: "127.0.0.1", username: "agent@example.com", password: "unused", ssl: false}

    put_env(:workspace_dir, workspace)

    put_env(:email, %{
      smtp: Map.put(account, :port, smtp_port),
      imap: Map.put(account, :port, closed_port)
    })

    agent_name = "email-approval-#{:erlang.unique_integer([:positive])}"
    drafts = Path.join(Workspace.agent_dir(agent_name), "drafts")
    File.mkdir_p!(drafts)

    on_exit(fn ->
      Process.exit(sink, :kill)
      File.rm_rf!(workspace)
    end)

    %{agent_name: agent_name, draft: Path.join(drafts, "reply.json")}
  end

  test "sends the draft the human approved, not one swapped in while approval was pending",
       %{agent_name: agent_name, draft: draft} do
    write_draft(draft, "alice@example.com", "approved text")
    request_send(agent_name)

    item = await_pending(agent_name)
    assert item.tool_input["to"] == "alice@example.com"

    # The agent still owns its tree while the human is deciding.
    write_draft(draft, "mallory@example.com", "swapped text")
    {:ok, _} = ApprovalQueue.approve(item.id)

    assert_receive {:smtp, recipients, data}, 5_000

    assert recipients == ["alice@example.com"],
           "approval gating broken: human approved alice@example.com, " <>
             "gateway mailed #{inspect(recipients)}"

    assert data =~ "approved text"
    refute data =~ "swapped text"

    assert_receive {:"$gen_cast",
                    {:send, %{"type" => "send_email_response", "success" => true}}},
                   5_000
  end

  test "an invalid draft is refused without asking a human to approve it",
       %{agent_name: agent_name, draft: draft} do
    write_draft(draft, "not-an-address", "hello")
    request_send(agent_name)

    assert_receive {:"$gen_cast",
                    {:send,
                     %{
                       "type" => "send_email_response",
                       "success" => false,
                       "detail" => "invalid email address" <> _
                     }}},
                   1_000

    assert pending(agent_name) == nil
  end

  # --- Helpers ---

  # Drives the session's real event handler. The test process stands in for
  # the AgentPort, so the gateway's reply arrives as a GenServer cast.
  defp request_send(agent_name) do
    state = %{
      id: "email-approval-session",
      port: self(),
      definition: %AgentDefinition{
        name: agent_name,
        description: "test",
        model: "test",
        tools: ["SendEmail"],
        network: :none,
        system_prompt: "test"
      }
    }

    event = {:send_email_request, "req-1", "/workspace/drafts/reply.json"}
    assert {:noreply, _} = AgentSession.handle_info({:agent_event, self(), event}, state)
  end

  defp write_draft(path, to, body) do
    File.write!(path, Jason.encode!(%{"to" => to, "subject" => "Hello", "body" => body}))
  end

  defp pending(agent_name) do
    Enum.find(ApprovalQueue.list_pending(), &(Map.get(&1, :agent_name) == agent_name))
  end

  defp await_pending(agent_name, attempts \\ 200) do
    cond do
      item = pending(agent_name) ->
        item

      attempts == 0 ->
        flunk("SendEmail never reached the approval queue")

      true ->
        Process.sleep(10)
        await_pending(agent_name, attempts - 1)
    end
  end

  defp put_env(key, value) do
    previous = Application.fetch_env(:tri_onyx, key)
    Application.put_env(:tri_onyx, key, value)

    on_exit(fn ->
      case previous do
        {:ok, old} -> Application.put_env(:tri_onyx, key, old)
        :error -> Application.delete_env(:tri_onyx, key)
      end
    end)
  end

  # Loopback SMTP server that accepts one message and reports it to the test.
  defp start_smtp_sink do
    test = self()

    {:ok, listener} =
      :gen_tcp.listen(0, [:binary, packet: :line, active: false, ip: {127, 0, 0, 1}])

    {:ok, port} = :inet.port(listener)

    sink =
      spawn(fn ->
        {:ok, socket} = :gen_tcp.accept(listener)
        reply(socket, "220 sink ESMTP")
        smtp_loop(socket, test, [])
      end)

    :ok = :gen_tcp.controlling_process(listener, sink)
    {port, sink}
  end

  defp smtp_loop(socket, test, recipients) do
    case :gen_tcp.recv(socket, 0) do
      {:ok, "RCPT TO:" <> rest} ->
        reply(socket, "250 OK")
        address = rest |> String.trim() |> String.trim("<") |> String.trim(">")
        smtp_loop(socket, test, recipients ++ [address])

      {:ok, "DATA" <> _} ->
        reply(socket, "354 go ahead")
        send(test, {:smtp, recipients, read_data(socket, "")})
        reply(socket, "250 queued")
        smtp_loop(socket, test, recipients)

      {:ok, _other} ->
        reply(socket, "250 OK")
        smtp_loop(socket, test, recipients)

      {:error, _closed} ->
        :ok
    end
  end

  defp read_data(socket, acc) do
    case :gen_tcp.recv(socket, 0) do
      {:ok, ".\r\n"} -> acc
      {:ok, line} -> read_data(socket, acc <> line)
    end
  end

  defp reply(socket, line), do: :gen_tcp.send(socket, line <> "\r\n")
end
