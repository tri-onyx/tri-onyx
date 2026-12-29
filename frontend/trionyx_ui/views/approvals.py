import json

from django.http import HttpResponse

from trionyx_ui import gateway
from trionyx_ui.views.helpers import escape as _esc


def approvals_badge(request):
    """Returns just the badge count for HTMX polling."""
    count = gateway.get_approval_count()
    if count:
        html = (
            f'<span class="notif-badge">{count}</span>'
            f'<span class="notif-dot"></span>'
        )
    else:
        html = ""
    return HttpResponse(html)


def approvals_dropdown(request):
    """Returns the full dropdown content."""
    items = gateway.get_approvals()
    if not items:
        return HttpResponse(
            '<div class="notif-empty">No pending approvals</div>'
        )

    parts = []
    for item in items:
        parts.append(_render_item(item))
    return HttpResponse("\n".join(parts))


def approval_action(request, item_id):
    if request.method != "POST":
        return HttpResponse(status=405)

    action = request.POST.get("action", "")
    kind = request.POST.get("kind", "bcp")

    try:
        if action == "approve":
            gateway.approve_item(item_id, kind)
        elif action == "reject":
            reason = request.POST.get("reason", "")
            gateway.reject_item(item_id, kind, reason)
        else:
            return HttpResponse(status=400)
    except Exception:
        return HttpResponse(
            '<div class="notif-item notif-item-error">Action failed</div>',
            content_type="text/html",
        )

    resp = HttpResponse("")
    resp["HX-Trigger"] = "notif-refresh, badge-refresh"
    return resp


def _render_tool_input(tool_input: dict) -> str:
    """Render every field of an action's input, in full.

    This is what the human decides on, and the requesting agent wrote it, so
    nothing may be dropped or truncated (the one-line tool briefs do both).
    Shortest values come first so a padded field cannot push a short one,
    such as an email recipient, out of view.
    """
    fields = [
        (key, value if isinstance(value, str) else json.dumps(value, ensure_ascii=False))
        for key, value in tool_input.items()
    ]
    fields.sort(key=lambda field: len(field[1]))
    return "".join(
        f'<div class="notif-input"><span class="notif-input-key">{_esc(key)}</span>'
        f'{_esc(value)}</div>'
        for key, value in fields
    )


def _render_item(item: dict) -> str:
    kind = item.get("kind", "bcp")
    item_id = item.get("id", "")
    submitted = item.get("submitted_at", "")

    if kind == "bcp":
        from_agent = _esc(item.get("from_agent", ""))
        to_agent = _esc(item.get("to_agent", ""))
        query = _esc(item.get("query", ""))
        justification = _esc(item.get("justification", ""))
        action_desc = f"{from_agent} to {to_agent}"

        desc = (
            f'<div class="notif-item-header">'
            f'<span class="notif-kind notif-kind-bcp">BCP</span>'
            f'<span class="notif-agents">{from_agent} &rarr; {to_agent}</span>'
            f'</div>'
        )
        if query:
            desc += f'<div class="notif-detail">{query}</div>'
        if justification:
            desc += f'<div class="notif-detail notif-justification">{justification}</div>'
    else:
        agent = _esc(item.get("agent_name", ""))
        tool = _esc(item.get("tool_name", ""))
        tool_input = item.get("tool_input", {})
        action_desc = f"{tool} for {agent}"

        desc = (
            f'<div class="notif-item-header">'
            f'<span class="notif-kind notif-kind-action">Action</span>'
            f'<span class="notif-agents">{agent}</span>'
            f'</div>'
            f'<div class="notif-detail">{_esc(tool)}</div>'
            f'{_render_tool_input(tool_input)}'
        )

    return (
        f'<div class="notif-item" id="notif-{_esc(item_id)}">'
        f'{desc}'
        f'<div class="notif-actions">'
        f'<button class="btn-notif btn-notif-approve"'
        f' hx-post="/approvals/{_esc(item_id)}"'
        f' hx-vals=\'{json.dumps({"action": "approve", "kind": kind})}\''
        f' hx-target="#notif-{_esc(item_id)}"'
        f' hx-swap="outerHTML"'
        f' aria-label="Approve {action_desc}"'
        f'>Approve</button>'
        f'<button class="btn-notif btn-notif-reject"'
        f' hx-post="/approvals/{_esc(item_id)}"'
        f' hx-vals=\'{json.dumps({"action": "reject", "kind": kind})}\''
        f' hx-target="#notif-{_esc(item_id)}"'
        f' hx-swap="outerHTML"'
        f' aria-label="Reject {action_desc}"'
        f'>Reject</button>'
        f'</div>'
        f'</div>'
    )




