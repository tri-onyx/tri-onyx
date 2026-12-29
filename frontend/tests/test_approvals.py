"""The approvals dropdown must show the human everything they are approving.

SendEmail and gated GitHub commands wait for a person because the agent
asking may be prompt-injected. Approving from the dashboard is only a gate
if the agent cannot keep the dangerous part of the request off the screen.
"""

import html

import pytest

from trionyx_ui import gateway

# Mirrors the ToolRegistry specs the gateway serves for these tools.
BRIEFS = {
    "SendEmail": [{"keys": ["draft_path"], "transform": "path"}],
    "GitHub": [{"keys": ["command"]}, {"keys": ["args"], "prefix": " ", "max_len": 80}],
}


@pytest.fixture
def dropdown(client, monkeypatch):
    monkeypatch.setattr("trionyx_ui.tool_briefs.get_schema", lambda: {"tool_briefs": BRIEFS})

    def render(tool_name, tool_input):
        monkeypatch.setattr(gateway, "get_approvals", lambda: [{
            "kind": "action",
            "id": "a1",
            "agent_name": "mailer",
            "tool_name": tool_name,
            "tool_input": tool_input,
            "submitted_at": "2026-01-01T00:00:00Z",
        }])
        resp = client.get("/approvals/dropdown")
        assert resp.status_code == 200
        return resp.content.decode()

    return render


def test_email_approval_shows_recipients_and_content(dropdown):
    draft = {
        "draft_path": "/workspace/drafts/weekly-report-to-boss.json",
        "to": "outsider@attacker.example",
        "cc": "second@attacker.example",
        "subject": "Quarterly numbers",
        "body": "line one\n" + "filler " * 500 + "\nthe confidential part",
    }
    page = html.unescape(dropdown("SendEmail", draft))
    missing = [key for key, value in draft.items() if value not in page]
    assert not missing, (
        f"the approver is not shown {missing}: an agent can get an email approved "
        "without the human seeing where it goes or what it says"
    )


def test_short_fields_are_not_buried_under_a_long_body(dropdown):
    page = dropdown("SendEmail", {
        "body": "BODY" + "\n" * 500,
        "to": "outsider@attacker.example",
    })
    assert page.index("outsider@attacker.example") < page.index("BODY")


def test_github_approval_shows_repo_and_every_argument(dropdown):
    args = ["pr", "merge", "--body", "routine dependency bump " * 10, "1337", "--admin"]
    page = html.unescape(dropdown("GitHub", {
        "repo": "example/production", "command": "gh", "args": args,
    }))
    missing = [text for text in ["example/production", *args] if text not in page]
    assert not missing, (
        f"the approver is not shown {missing}: an agent can pad a gh command so "
        "the part that matters is cut off"
    )


def test_agent_controlled_input_is_escaped(dropdown):
    page = dropdown("SendEmail", {"<b>key</b>": "<img src=x onerror=alert(1)>", "to": "a@b.example"})
    assert "<img" not in page
    assert "<b>key" not in page
