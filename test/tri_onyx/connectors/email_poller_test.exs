defmodule TriOnyx.Connectors.Email.PollerTest do
  # async: false — the poller reads the global :email and :workspace_dir config.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias TriOnyx.Connectors.Email.Poller

  @agent "poller-test-agent"

  @good_mail "From: friend@example.com\r\nSubject: hello\r\nMIME-Version: 1.0\r\n" <>
               "Content-Type: text/plain; charset=utf-8\r\n\r\nstill delivered\r\n"

  setup do
    workspace = Path.expand("tmp/test-email-poller-#{:erlang.unique_integer([:positive])}")
    File.mkdir_p!(workspace)

    previous = Application.get_env(:tri_onyx, :workspace_dir)
    Application.put_env(:tri_onyx, :workspace_dir, workspace)

    on_exit(fn ->
      Application.delete_env(:tri_onyx, :email)
      Application.put_env(:tri_onyx, :workspace_dir, previous)
      File.rm_rf!(workspace)
    end)

    :ok
  end

  describe "a hostile inbound mail must not stop the poller" do
    test "malformed Content-Type (MIME decoder throws)" do
      bad =
        "From: attacker@example.com\r\nSubject: x\r\nMIME-Version: 1.0\r\n" <>
          "Content-Type: garbage\r\n\r\nbody\r\n"

      assert_poll_survives(bad)
      assert_received {:last_uid, "2"}
    end

    test "body that is not valid UTF-8 (JSON encoder raises)" do
      bad =
        "From: attacker@example.com\r\nSubject: x\r\nMIME-Version: 1.0\r\n" <>
          "Content-Type: application/octet-stream\r\nContent-Transfer-Encoding: base64\r\n\r\n" <>
          Base.encode64("abc" <> <<0xFF, 0xFE>> <> "def") <> "\r\n"

      assert_poll_survives(bad)

      assert_received {:last_uid, "2"}

      # The mail itself is still delivered, with the undecodable bytes replaced.
      message = read_message("1")
      assert message["from"] == "attacker@example.com"
      assert message["body_text"] =~ "abc\uFFFD"
      assert message["body_text"] =~ "def"
    end
  end

  # Polls a mailbox holding `bad` (UID 1) followed by a normal mail (UID 2) and
  # asserts that the poller outlives the first and delivers the second.
  defp assert_poll_survives(bad) do
    port = start_fake_imap(%{1 => bad, 2 => @good_mail})

    Application.put_env(:tri_onyx, :email,
      imap: %{
        host: "127.0.0.1",
        port: port,
        username: "user",
        password: "unused",
        ssl: false,
        poll_interval_ms: 3_600_000,
        agent_name: @agent
      }
    )

    capture_log(fn ->
      pid = start_supervised!(Supervisor.child_spec(Poller, restart: :temporary))
      ref = Process.monitor(pid)

      # init/1 queues the first :poll, so this returns once that poll is done
      # (or exits if the poll killed the process).
      try do
        send(self(), {:last_uid, :sys.get_state(pid).last_uid})
      catch
        :exit, _ ->
          assert_receive {:DOWN, ^ref, :process, _, reason}

          flunk(
            "one inbound email crashed the poller, which retries the same mail on every " <>
              "restart until the gateway supervisor gives up: #{inspect(reason, limit: 5)}"
          )
      end
    end)

    assert read_message("2")["body_text"] =~ "still delivered"
  end

  defp read_message(uid) do
    [TriOnyx.Workspace.agent_dir(@agent), "inbox", uid, "message.json"]
    |> Path.join()
    |> File.read!()
    |> Jason.decode!()
  end

  # Minimal loopback IMAP server: just the commands the poller issues.
  defp start_fake_imap(mailbox) do
    {:ok, listen} =
      :gen_tcp.listen(0, [:binary, packet: :line, active: false, ip: {127, 0, 0, 1}])

    {:ok, port} = :inet.port(listen)
    start_supervised!({Task, fn -> accept_loop(listen, mailbox) end})
    port
  end

  defp accept_loop(listen, mailbox) do
    {:ok, socket} = :gen_tcp.accept(listen)
    :gen_tcp.send(socket, "* OK ready\r\n")
    serve(socket, mailbox)
    accept_loop(listen, mailbox)
  end

  defp serve(socket, mailbox) do
    with {:ok, line} <- :gen_tcp.recv(socket, 0),
         [tag | command] = String.split(line) do
      :gen_tcp.send(socket, [reply(command, mailbox), tag, " OK done\r\n"])
      serve(socket, mailbox)
    end
  end

  defp reply(["UID", "SEARCH" | _], mailbox) do
    uids = mailbox |> Map.keys() |> Enum.sort() |> Enum.join(" ")
    "* SEARCH #{uids}\r\n"
  end

  defp reply(["UID", "FETCH", uid | _], mailbox) do
    raw = Map.fetch!(mailbox, String.to_integer(uid))
    ["* 1 FETCH (UID #{uid} BODY[] {#{byte_size(raw)}}\r\n", raw, ")\r\n"]
  end

  defp reply(_, _mailbox), do: ""
end
