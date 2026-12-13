"""A malformed event from a room member must not take the Matrix bridge down.

nio runs event callbacks inline inside ``AsyncClient.sync()``; an exception
raised by a callback propagates out of ``sync()`` and ends
``MatrixAdapter._sync_loop`` for good (it logs "sync loop crashed" and
never restarts, while ``health()`` keeps reporting ``connected``). Event
content is arbitrary JSON chosen by the sender, so any member of a
configured room — trusted or not — must not be able to raise out of a
callback.
"""

import asyncio

import pytest
from nio import Event, MatrixRoom

from connector.adapters.matrix import MatrixAdapter
from connector.config import AdapterConfig, RoomConfig

ROOM_ID = "!room:example.org"
BOT_ID = "@bot:example.org"


def _text_event(event_id: str, content: dict) -> Event:
    return Event.parse_event(
        {
            "type": "m.room.message",
            "event_id": event_id,
            "sender": "@mallory:example.org",
            "origin_server_ts": 1,
            "content": content,
        }
    )


@pytest.fixture
async def started_adapter(monkeypatch):
    """A MatrixAdapter with its nio callbacks registered but no network sync."""

    async def no_sync(self):
        return None

    monkeypatch.setattr(MatrixAdapter, "_sync_loop", no_sync)

    config = AdapterConfig(
        enabled=True,
        homeserver="https://matrix.invalid",
        user_id=BOT_ID,
        device_id="TESTDEVICE",
        access_token="dummy",
        rooms={ROOM_ID: RoomConfig(agent="main", mode="all", merge_window_ms=0)},
    )
    adapter = MatrixAdapter(config)
    dispatched = []

    async def on_message(msg):
        dispatched.append(msg)

    await adapter.start(on_message)
    adapter._initial_sync_done = True
    try:
        yield adapter, dispatched
    finally:
        await adapter.stop()


@pytest.mark.parametrize(
    "relates_to",
    ["not-an-object", ["not", "an", "object"]],
    ids=["string", "list"],
)
async def test_malformed_room_message_cannot_kill_the_sync_loop(started_adapter, relates_to):
    adapter, dispatched = started_adapter
    room = MatrixRoom(ROOM_ID, BOT_ID)

    bad = _text_event("$bad", {"msgtype": "m.text", "body": "hi", "m.relates_to": relates_to})
    try:
        # Exactly how nio's sync() hands a timeline event to our callbacks.
        await adapter._client._on_event(bad, room)
    except Exception as exc:  # pragma: no cover - this is the failure mode
        pytest.fail(
            "A room member's malformed m.relates_to escaped the Matrix event "
            "callback; inside sync() this kills the adapter's only sync loop, "
            f"silencing every Matrix room until the connector restarts: {exc!r}"
        )

    good = _text_event("$good", {"msgtype": "m.text", "body": "still here"})
    await adapter._client._on_event(good, room)
    await asyncio.sleep(0.05)

    assert [m.content for m in dispatched] == ["still here"], (
        "well-formed messages must keep flowing after a malformed one"
    )
