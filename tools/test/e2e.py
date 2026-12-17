"""End-to-end checks for the ArborTab extension in the sandbox Chrome (start it with
tools/dev/dev.py first).

    uv run --with websocket-client python tools/test/e2e.py tree       # open / collapse / close
    uv run --with websocket-client python tools/test/e2e.py drop       # drop protocol
    uv run --with websocket-client python tools/test/e2e.py cross-window-drop # subtree transfer between ArborTab windows
    uv run --with websocket-client python tools/test/e2e.py boundary-snap # grouped block snapping
    uv run --with websocket-client python tools/test/e2e.py tree-visual

The native drop detection needs a real mouse drag, which cannot be automated reliably; the
`drop` and `drag-out` scenarios drive everything downstream of it through the extension's test
hooks (`arbortab.__testDragBegin` / `__testDrop` / `__testDragOut` / `__testDragEnd`). The
`boundary-snap` scenario uses Chrome's real tabs.group API without requiring tabGroups permission.
"""
from __future__ import annotations

import argparse
import json
import sys
import time
import urllib.request

import websocket

CDP_PORT = 9334


def http(path: str):
    with urllib.request.urlopen(f"http://127.0.0.1:{CDP_PORT}{path}", timeout=10) as response:
        return json.load(response)


def browser_ws():
    return websocket.create_connection(http("/json/version")["webSocketDebuggerUrl"], timeout=30)


class Session:
    def __init__(self, ws, session_id: str | None = None):
        self.ws = ws
        self.session_id = session_id
        self.next_id = 0

    def call(self, method: str, params: dict | None = None, timeout: float = 30.0):
        self.next_id += 1
        message = {"id": self.next_id, "method": method, "params": params or {}}
        if self.session_id:
            message["sessionId"] = self.session_id
        self.ws.send(json.dumps(message))
        deadline = time.time() + timeout
        while time.time() < deadline:
            data = json.loads(self.ws.recv())
            if data.get("id") == self.next_id:
                if "error" in data:
                    raise RuntimeError(f"{method}: {data['error']}")
                return data.get("result", {})
        raise TimeoutError(method)

    def eval(self, expression: str, await_promise: bool = True):
        result = self.call("Runtime.evaluate", {
            "expression": expression,
            "returnByValue": True,
            "awaitPromise": await_promise,
        })
        if result.get("exceptionDetails"):
            raise RuntimeError(f"evaluate failed: {result['exceptionDetails']}")
        return result.get("result", {}).get("value")


EXTENSION_PATH = "src/background/service-worker.js"


def service_worker_session(browser: Session) -> Session:
    """Attach to the ArborTab service worker target (other extensions have workers too)."""
    targets = browser.call("Target.getTargets")["targetInfos"]
    workers = [t for t in targets
               if t["type"] == "service_worker" and EXTENSION_PATH in t.get("url", "")]
    if not workers:
        raise SystemExit("the ArborTab service worker is not running")
    target_id = workers[0]["targetId"]
    attached = browser.call("Target.attachToTarget", {"targetId": target_id, "flatten": True})
    return Session(browser.ws, attached["sessionId"])


def extension_state(worker: Session, browser: Session | None = None) -> dict:
    """Reads the service worker state, re-attaching if the worker was restarted."""
    last = None
    for attempt in range(6):
        try:
            return worker.eval("arbortab.getState()")
        except Exception as exc:  # noqa: BLE001
            last = exc
            time.sleep(0.8)
            if browser is not None and attempt >= 2:
                worker.__dict__.update(service_worker_session(browser).__dict__)
    raise RuntimeError(f"cannot read the extension state: {last}")


def window_tree(worker: Session, browser: Session | None = None) -> tuple[list[int], dict]:
    """First window as (pre-order tab ids, {tab: (parent or None, collapsed)})."""
    window = next(iter(extension_state(worker, browser)["windows"].values()))
    order = [int(tab) for tab in window["order"]]
    parents = {int(tab): int(parent) for tab, parent in window.get("parents", [])}
    collapsed = {int(tab) for tab in window.get("collapsed", [])}
    return order, {tab: (parents.get(tab), tab in collapsed) for tab in order}


def call_worker(worker: Session, expression: str, browser: Session | None = None):
    last = None
    for attempt in range(6):
        try:
            return worker.eval(expression)
        except Exception as exc:  # noqa: BLE001
            last = exc
            time.sleep(0.8)
            if browser is not None and attempt >= 2:
                worker.__dict__.update(service_worker_session(browser).__dict__)
    raise RuntimeError(f"extension call failed: {expression}: {last}")


def report(name: str, ok: bool, detail: str = "") -> bool:
    print(f"{'PASS' if ok else 'FAIL'} {name}{' — ' + detail if detail else ''}")
    return ok


def connect() -> tuple[Session, Session]:
    browser = Session(browser_ws())
    browser.call("Target.setDiscoverTargets", {"discover": True})
    for _ in range(8):
        try:
            return browser, service_worker_session(browser)
        except SystemExit:
            # Wake the worker with a tab event: an idle MV3 worker stops on its own.
            browser.call("Target.createTarget", {"url": "about:blank"})
            time.sleep(1.5)
    raise SystemExit("the ArborTab service worker did not start")


def tree_scenario() -> int:
    browser, worker = connect()
    state = extension_state(worker, browser)
    ok = report("extension connected to the native module", bool(state.get("connected")),
                json.dumps(state.get("features")))
    ok &= report("native layout feature enabled", bool(state.get("features", {}).get("layout")))
    native = state.get("native") or {}
    ok &= report("protocols are compatible", state.get("updateNeeded") is None,
                 f"module range {native.get('protocolMin')}..{native.get('protocolMax')}")
    ok &= report("offsets are ready", (native.get("offsets") or {}).get("status") == "ready",
                 json.dumps(native.get("offsets")))

    order_before, _ = window_tree(worker, browser)
    parent = order_before[0]

    # chrome.tabs.create with openerTabId is exactly what a link-opened tab produces.
    call_worker(
        worker,
        f"chrome.tabs.create({{url:'https://example.org/', openerTabId:{parent}, active:false}})",
        browser)
    time.sleep(2.0)

    order, nodes = window_tree(worker, browser)
    added = [tab for tab in order if tab not in order_before]
    ok &= report("new tab was added to the tree", len(order) == len(order_before) + 1,
                 f"{len(order_before)} -> {len(order)}")
    if not added:
        report("new tab is a child of its opener", False, "no new tab id found")
        return 1
    child = added[-1]
    ok &= report("new tab is a child of its opener", nodes.get(child, (None, False))[0] == parent,
                 f"child={child} parent={nodes.get(child, (None, None))[0]} expected={parent}")

    call_worker(worker, f"arbortab.toggleCollapsed({parent})", browser)
    time.sleep(0.8)
    _, nodes = window_tree(worker, browser)
    ok &= report("collapsing the parent collapses the subtree", nodes[parent][1] is True)

    call_worker(worker, f"chrome.tabs.update({child}, {{active:true}})", browser)
    time.sleep(1.2)
    _, nodes = window_tree(worker, browser)
    ok &= report("activating a hidden child expands its ancestors", nodes[parent][1] is False)

    # Keep one unrelated tab alive: closing every tab of the last window quits the browser.
    call_worker(worker, "chrome.tabs.create({url:'about:blank', active:false})", browser)
    time.sleep(0.8)
    order_before, _ = window_tree(worker, browser)
    call_worker(worker, f"arbortab.closeTree({parent})", browser)
    time.sleep(1.8)
    remaining, _ = window_tree(worker, browser)
    ok &= report("closing the parent removed the subtree",
                 child not in remaining and parent not in remaining,
                 f"{order_before} -> {remaining}")
    ok &= report("browser survived the whole scenario",
                 bool(extension_state(worker, browser).get("connected")))
    return 0 if ok else 1


def drop_scenario() -> int:
    browser, worker = connect()

    # A dedicated parent with two children plus an unrelated tab, so the test does not depend
    # on whatever tree the sandbox already has.
    parent = call_worker(
        worker, "chrome.tabs.create({url:'https://example.com/', active:false}).then(t => t.id)",
        browser)
    time.sleep(1.2)
    for url in ("https://example.org/", "https://www.iana.org/help/example-domains"):
        call_worker(worker, f"chrome.tabs.create({{url:'{url}', openerTabId:{parent}, active:false}})",
                    browser)
        time.sleep(1.2)
    first, second = call_worker(
        worker,
        f"chrome.tabs.get({parent})"
        f".then(anchor => chrome.tabs.query({{windowId: anchor.windowId}}))"
        f".then(ts => ts.filter(t => t.openerTabId === {parent}).sort((a,b) => a.index-b.index)"
        f".map(t => t.id))",
        browser)
    outsider = call_worker(
        worker, "chrome.tabs.create({url:'https://example.net/', active:false}).then(t => t.id)",
        browser)
    time.sleep(2.0)

    def parent_of(nodes: dict, tab: int):
        return nodes.get(tab, (None, None))[0]

    def drop(target: int, zone: str, dragged: int, settle: float = 2.0):
        call_worker(worker, f"arbortab.__testDrop({target}, '{zone}', {dragged})", browser)
        time.sleep(settle)
        return window_tree(worker, browser)

    order, nodes = window_tree(worker, browser)
    children = [tab for tab in order if parent_of(nodes, tab) == parent]
    ok = report("the new parent has two children", children == [first, second], f"children={children}")
    ok &= report("the outsider is top level", parent_of(nodes, outsider) is None)

    # Dragging a parent hides its subtree for the duration of the drag.
    call_worker(worker, f"arbortab.__testDragBegin({parent})", browser)
    time.sleep(1.2)
    _, nodes = window_tree(worker, browser)
    ok &= report("dragging a parent temporarily collapses it", nodes[parent][1] is True)
    call_worker(worker, "arbortab.__testDragEnd()", browser)
    time.sleep(1.2)
    _, nodes = window_tree(worker, browser)
    ok &= report("the temporary collapse is undone on drag end", nodes[parent][1] is False)

    # Middle drop: the outsider becomes the last child of the parent.
    order, nodes = drop(parent, "nest", outsider, settle=2.5)
    ok &= report("a middle drop nests the tab under the target",
                 parent_of(nodes, outsider) == parent, f"parent={parent_of(nodes, outsider)}")
    ok &= report("the nested tab sits after the target's existing subtree",
                 order.index(outsider) > max(order.index(c) for c in (first, second)), str(order))

    # Edge drop: a sibling reorder under the anchor's parent (top level here).
    order, nodes = drop(parent, "before", outsider)
    ok &= report("an edge drop keeps the tab top level",
                 parent_of(nodes, outsider) is None, f"parent={parent_of(nodes, outsider)}")
    ok &= report("the tab moved in front of the anchor",
                 order.index(outsider) < order.index(parent), str(order))

    # Dropping after the parent's subtree keeps the subtree contiguous.
    order, nodes = drop(parent, "after", outsider)
    subtree = [parent, first, second]
    ok &= report("an after-drop lands after the whole anchor subtree",
                 order.index(outsider) > max(order.index(t) for t in subtree), str(order))
    ok &= report("the anchor subtree stays contiguous",
                 order[order.index(parent):order.index(parent) + 3] == subtree, str(order))

    # A parent dropped onto its own descendant is refused (no cycles).
    order, nodes = drop(second, "nest", parent, settle=1.5)
    ok &= report("dropping a parent onto its descendant is refused",
                 parent_of(nodes, parent) is None and parent_of(nodes, second) == parent,
                 f"nodes={nodes}")

    ok &= report("browser still healthy", bool(extension_state(worker, browser).get("connected")))
    return 0 if ok else 1


def cross_window_drop_scenario() -> int:
    """Exercises subtree transfer to nest/before/after targets through the extension hook."""
    browser, worker = connect()
    target = call_worker(
        worker, "chrome.windows.create({url:'https://example.com/', focused:false})"
        ".then(w => w.id)", browser)
    anchor = call_worker(
        worker,
        f"chrome.tabs.create({{windowId:{target}, url:'https://example.org/', active:false}})"
        ".then(t => t.id)", browser)
    sibling = call_worker(
        worker,
        f"chrome.tabs.create({{windowId:{target}, openerTabId:{anchor}, "
        "url:'https://www.iana.org/help/example-domains', active:false}}).then(t => t.id)",
        browser)
    time.sleep(2.0)

    ok = True
    for zone in ('nest', 'before', 'after'):
        source_window = call_worker(
            worker, "chrome.windows.create({url:'https://example.net/', focused:false})"
            ".then(w => w.id)", browser)
        source_root = call_worker(
            worker,
            f"chrome.tabs.query({{windowId:{source_window}}}).then(ts => ts[0].id)", browser)
        source_child = call_worker(
            worker,
            f"chrome.tabs.create({{windowId:{source_window}, openerTabId:{source_root}, "
            "url:'https://example.edu/', active:false}}).then(t => t.id)", browser)
        time.sleep(1.5)
        call_worker(worker, f"arbortab.__testDrop({anchor}, '{zone}', {source_root})", browser)
        time.sleep(2.0)
        state = extension_state(worker, browser)['windows']
        destination = state.get(str(target), {})
        order = [int(tab) for tab in destination.get('order', [])]
        parents = {int(tab): int(owner) for tab, owner in destination.get('parents', [])}
        ok &= report(f"cross-window {zone} transferred the full subtree",
                     source_root in order and source_child in order
                     and parents.get(source_child) == source_root,
                     f"order={order} parents={parents}")
        if zone == 'nest':
            ok &= report("cross-window nest attaches the transferred root",
                          parents.get(source_root) == anchor)
        else:
            ok &= report(f"cross-window {zone} keeps the transferred root top-level",
                         source_root not in parents)
            expected = (order.index(source_root) < order.index(anchor)
                        if zone == 'before' else order.index(source_root) > order.index(sibling))
            ok &= report(f"cross-window {zone} lands at the requested sibling position", expected,
                         str(order))
        ok &= report("empty source window state was removed",
                     str(source_window) not in state, str(list(state)))

    ok &= report("browser still healthy", bool(extension_state(worker, browser).get("connected")))
    return 0 if ok else 1


def drag_out_scenario() -> int:
    """Exercises dragOut downstream of native hit-testing; this is not a real mouse drag."""
    browser, worker = connect()
    parent = call_worker(
        worker, "chrome.tabs.create({url:'https://example.com/', active:false}).then(t => t.id)",
        browser)
    time.sleep(1.0)
    children = []
    for url in ("https://example.org/", "https://www.iana.org/help/example-domains"):
        child = call_worker(
            worker,
            f"chrome.tabs.create({{url:'{url}', openerTabId:{parent}, active:false}}).then(t => t.id)",
            browser)
        children.append(child)
        time.sleep(1.0)
    source_window = call_worker(worker, f"chrome.tabs.get({parent}).then(t => t.windowId)", browser)
    source_tree = extension_state(worker, browser)["windows"].get(str(source_window), {})
    source_parents = {int(tab): int(owner) for tab, owner in source_tree.get("parents", [])}
    ok = report("drag-out fixture is a parent with two children",
                all(source_parents.get(child) == parent for child in children),
                str(source_parents))

    call_worker(worker, f"arbortab.__testDragBegin({parent})", browser)
    # Deliberately far outside the source window: the extension must clamp the DIP position or
    # retry windows.create without bounds instead of losing the drag-out.
    call_worker(worker, f"arbortab.__testDragOut({parent}, 100000, 100000)", browser)
    call_worker(worker, "arbortab.__testDragEnd()", browser)
    time.sleep(2.0)

    moved_tabs = call_worker(
        worker,
        f"Promise.all({json.dumps([parent, *children])}.map(id => chrome.tabs.get(id)))"
        ".then(ts => ts.map(t => ({id:t.id, windowId:t.windowId, index:t.index})))",
        browser)
    target_window = moved_tabs[0]["windowId"]
    state = extension_state(worker, browser)
    target_tree = state["windows"].get(str(target_window), {})
    parents = {int(tab): int(owner) for tab, owner in target_tree.get("parents", [])}
    order = [int(tab) for tab in target_tree.get("order", [])]

    ok &= report("drag-out created another window", target_window != source_window,
                 f"{source_window} -> {target_window}")
    ok &= report("out-of-range DIP coordinates still created the window",
                 target_window != source_window)
    ok &= report("the complete subtree moved to one window",
                 all(tab["windowId"] == target_window for tab in moved_tabs),
                 json.dumps(moved_tabs))
    ok &= report("drag-out preserved subtree pre-order", order[:3] == [parent, *children], str(order))
    ok &= report("drag-out preserved parent relations",
                 all(parents.get(child) == parent for child in children), str(parents))
    ok &= report("temporary collapse was restored",
                 parent not in {int(tab) for tab in target_tree.get("collapsed", [])})

    call_worker(worker, f"chrome.windows.remove({target_window})", browser)
    time.sleep(1.0)
    ok &= report("browser survived the drag-out scenario",
                 bool(extension_state(worker, browser).get("connected")))
    return 0 if ok else 1


def boundary_snap_scenario() -> int:
    """Groups tree children through chrome.tabs and checks nearest-boundary snapping."""
    browser, worker = connect()

    def fixture():
        parent = call_worker(
            worker, "chrome.tabs.create({url:'https://example.com/', active:false}).then(t => t.id)",
            browser)
        time.sleep(0.8)
        children = []
        for url in ("https://example.org/", "https://example.net/",
                    "https://www.iana.org/help/example-domains"):
            child = call_worker(
                worker,
                f"chrome.tabs.create({{url:'{url}', openerTabId:{parent}, active:false}})"
                ".then(t => t.id)",
                browser)
            children.append(child)
            time.sleep(0.7)
        return parent, children

    def tab_positions(ids):
        return call_worker(
            worker,
            f"Promise.all({json.dumps(ids)}.map(id => chrome.tabs.get(id)))"
            ".then(ts => ts.map(t => ({id:t.id,index:t.index,groupId:t.groupId})))",
            browser)

    front_parent, front_children = fixture()
    call_worker(worker, f"chrome.tabs.group({{tabIds:[{front_children[0]}]}})", browser)
    time.sleep(2.0)
    front_tabs = {tab["id"]: tab for tab in tab_positions([front_parent, *front_children])}
    front_state = extension_state(worker, browser)["windows"]
    front_window = call_worker(
        worker, f"chrome.tabs.get({front_parent}).then(t => t.windowId)", browser)
    front_tree = front_state[str(front_window)]
    front_parents = {int(tab): int(owner) for tab, owner in front_tree.get("parents", [])}
    ok = report("front grouped block snapped before the top-level subtree",
                front_tabs[front_children[0]]["index"] < front_tabs[front_parent]["index"],
                json.dumps(list(front_tabs.values())))
    ok &= report("front snap preserved the remaining child relations",
                 all(front_parents.get(tab) == front_parent for tab in front_children[1:]),
                 str(front_parents))

    back_parent, back_children = fixture()
    call_worker(worker, f"chrome.tabs.group({{tabIds:[{back_children[1]}]}})", browser)
    time.sleep(2.0)
    back_tabs = {tab["id"]: tab for tab in tab_positions([back_parent, *back_children])}
    back_state = extension_state(worker, browser)["windows"]
    back_window = call_worker(
        worker, f"chrome.tabs.get({back_parent}).then(t => t.windowId)", browser)
    back_tree = back_state[str(back_window)]
    back_parents = {int(tab): int(owner) for tab, owner in back_tree.get("parents", [])}
    ok &= report("back grouped block snapped after the top-level subtree",
                 back_tabs[back_children[1]]["index"] > back_tabs[back_children[2]]["index"],
                 json.dumps(list(back_tabs.values())))
    ok &= report("back snap preserved the remaining child relations",
                 back_parents.get(back_children[0]) == back_parent
                 and back_parents.get(back_children[2]) == back_parent,
                 str(back_parents))

    entering_parent, entering_children = fixture()
    entering_group = call_worker(
        worker, f"chrome.tabs.group({{tabIds:[{entering_children[1]}]}})", browser)
    call_worker(
        worker,
        f"chrome.tabs.ungroup([{entering_children[1]}]).then(() => {entering_group})",
        browser)
    time.sleep(2.0)
    entering_tabs = {
        tab["id"]: tab for tab in tab_positions([entering_parent, *entering_children])
    }
    entering_state = extension_state(worker, browser)["windows"]
    entering_window = call_worker(
        worker, f"chrome.tabs.get({entering_parent}).then(t => t.windowId)", browser)
    entering_tree = entering_state[str(entering_window)]
    entering_parents = {
        int(tab): int(owner) for tab, owner in entering_tree.get("parents", [])
    }
    ok &= report("an ungrouped tab became a root at the nearest subtree boundary",
                 entering_parents.get(entering_children[1]) is None
                 and entering_tabs[entering_children[1]]["index"]
                 > entering_tabs[entering_children[2]]["index"],
                 json.dumps(list(entering_tabs.values())))
    ok &= report("ungroup snapping preserved the old subtree relations",
                 entering_parents.get(entering_children[0]) == entering_parent
                 and entering_parents.get(entering_children[2]) == entering_parent,
                 str(entering_parents))
    ok &= report("browser survived the boundary-snap scenario",
                 bool(extension_state(worker, browser).get("connected")))
    return 0 if ok else 1


def tree_visual() -> int:
    """Builds a small tree so the strip can be inspected (and screenshotted) by hand."""
    browser, worker = connect()
    order, _ = window_tree(worker, browser)
    parent = order[0]
    for url in ("https://example.org/", "https://www.iana.org/help/example-domains"):
        call_worker(worker, f"chrome.tabs.create({{url:'{url}', openerTabId:{parent}, active:false}})",
                    browser)
        time.sleep(1.2)
    time.sleep(1.0)
    print(json.dumps(extension_state(worker, browser)["windows"], indent=1))
    return 0


SCENARIOS = {
    "tree": tree_scenario,
    "drop": drop_scenario,
    "cross-window-drop": cross_window_drop_scenario,
    "boundary-snap": boundary_snap_scenario,
    "tree-visual": tree_visual,
}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("scenario", choices=list(SCENARIOS))
    return SCENARIOS[parser.parse_args().scenario]()


if __name__ == "__main__":
    sys.exit(main())
