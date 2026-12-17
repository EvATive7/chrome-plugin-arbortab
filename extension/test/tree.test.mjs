// Unit tests for the pure ordered-tree model: node --test extension/test/tree.test.mjs
//
// The model stores only relations: an ordered root list plus an ordered child list per node.
// The strip order is always the pre-order walk, never stored.
import test from 'node:test';
import assert from 'node:assert/strict';
import * as tree from '../src/background/tree.js';

function build(order, parents = {}) {
  const state = tree.createWindowState(order);
  for (const [tabId, parentId] of Object.entries(parents)) {
    tree.attachAsLastChild(state, Number(tabId), parentId);
  }
  tree.adoptOrder(state, order);
  return state;
}

function applySnapSteps(order, steps) {
  const result = [...order];
  for (const step of steps) {
    for (const tabId of step.tabIds) {
      result.splice(result.indexOf(tabId), 1);
    }
    const positions = step.blockIds.map((tabId) => result.indexOf(tabId));
    const at = step.moveTo === 'before-block'
      ? Math.min(...positions)
      : Math.max(...positions) + 1;
    result.splice(at, 0, ...step.tabIds);
  }
  return result;
}

test('preorder is the strip order', () => {
  const state = build([1, 2, 3, 4, 5], { 2: 1, 3: 1, 4: 3 });
  assert.deepEqual(tree.preorder(state), [1, 2, 3, 4, 5]);
  assert.equal(tree.depthOf(state, 1), 0);
  assert.equal(tree.depthOf(state, 2), 1);
  assert.equal(tree.depthOf(state, 4), 2);
});

test('attachAsLastChild appends and refuses cycles', () => {
  const state = build([1, 2, 3], { 2: 1, 3: 2 });
  tree.attachAsLastChild(state, 5, 1);
  assert.deepEqual(tree.childIdsOf(state, 1), [2, 5]);
  assert.equal(tree.parentOf(state, 5), 1);
  assert.equal(tree.attachAsLastChild(state, 1, 3), false);
  assert.equal(tree.attachAsLastChild(state, 1, 1), false);
  assert.equal(tree.parentOf(state, 1), null);
});

test('insertSibling reorders without changing the parent', () => {
  const state = build([1, 2, 3, 4], { 3: 1, 4: 1 });
  // "4" goes before "3": still a child of 1.
  tree.insertSibling(state, 4, 3, 'before');
  assert.deepEqual(tree.childIdsOf(state, 1), [4, 3]);
  assert.equal(tree.parentOf(state, 4), 1);
  // A root moves next to another root.
  tree.insertSibling(state, 2, 1, 'before');
  assert.deepEqual(state.roots, [2, 1]);
  assert.equal(tree.parentOf(state, 2), null);
});

test('subtreeIds is contiguous in strip order', () => {
  const state = build([1, 2, 3, 4, 5], { 2: 1, 3: 1, 4: 2 });
  assert.deepEqual(tree.subtreeIds(state, 1), [1, 2, 4, 3]);
  assert.deepEqual(tree.descendantsOf(state, 1), [2, 4, 3]);
  assert.deepEqual(tree.subtreeIds(state, 5), [5]);
});

test('collapsed ancestors hide descendants', () => {
  const state = build([1, 2, 3], { 2: 1, 3: 2 });
  tree.setCollapsed(state, 1, true);
  assert.equal(tree.isHidden(state, 2), true);
  assert.equal(tree.isHidden(state, 3), true);
  assert.equal(tree.isHidden(state, 1), false);
  assert.equal(tree.hiddenCount(state, 1), 2);
  assert.deepEqual(tree.expandAncestors(state, 3), [1]);
  assert.equal(tree.isHidden(state, 3), false);
});

test('removeTab promotes the children into its slot', () => {
  const state = build([1, 2, 3, 4], { 2: 1, 3: 2, 4: 2 });
  tree.removeTab(state, 2);
  assert.equal(tree.parentOf(state, 3), 1);
  assert.deepEqual(tree.childIdsOf(state, 1), [3, 4]);
  assert.deepEqual(tree.preorder(state), [1, 3, 4]);
});

test('adoptOrder keeps parents and re-derives sibling order', () => {
  const state = build([1, 2, 3, 4], { 3: 1, 4: 1 });
  // Chrome reports the children in the opposite order.
  tree.adoptOrder(state, [1, 4, 3, 2]);
  assert.deepEqual(tree.childIdsOf(state, 1), [4, 3]);
  assert.equal(tree.parentOf(state, 3), 1);
  assert.equal(tree.parentOf(state, 2), null);
  assert.deepEqual(tree.preorder(state), [1, 4, 3, 2]);
});

test('reconcile drops dead tabs and adopts unknown ones', () => {
  const state = build([1, 2, 3], { 2: 1, 3: 1 });
  tree.reconcile(state, [1, 3, 4]);
  assert.equal(state.nodes.has(2), false);
  assert.deepEqual(tree.preorder(state), [1, 3, 4]);
});

test('unknown tabs become roots at their strip position, not at the end', () => {
  // 5 was opened next to 2 (e.g. inside a tab group or beside a split view).
  const state = build([1, 2, 3, 4], { 4: 3 });
  tree.reconcile(state, [1, 2, 5, 3, 4]);
  assert.equal(tree.parentOf(state, 5), null);
  assert.deepEqual(tree.preorder(state), [1, 2, 5, 3, 4]);
});

test('unknown tabs inside a subtree land after that subtree', () => {
  const state = build([1, 2, 3], { 2: 1, 3: 1 });
  tree.reconcile(state, [1, 2, 9, 3]);
  assert.equal(tree.parentOf(state, 9), null);
  assert.deepEqual(tree.preorder(state), [1, 2, 3, 9]);
});

test('promoteOut lifts the children into the slot and makes the tab a root', () => {
  const state = build([1, 2, 3, 4, 5], { 2: 1, 3: 2, 4: 2, 5: 1 });
  tree.promoteOut(state, 2);
  tree.adoptOrder(state, [1, 2, 3, 4, 5]);
  assert.equal(tree.parentOf(state, 2), null);
  assert.deepEqual(tree.childIdsOf(state, 2), []);
  assert.deepEqual(tree.childIdsOf(state, 1), [3, 4, 5]);
  assert.deepEqual(tree.preorder(state), [1, 3, 4, 5, 2]);
});

test('promoteOut on a leaf only detaches it', () => {
  const state = build([1, 2, 3], { 2: 1 });
  tree.promoteOut(state, 2);
  tree.adoptOrder(state, [1, 2, 3]);
  assert.equal(tree.parentOf(state, 2), null);
  assert.deepEqual(tree.preorder(state), [1, 2, 3]);
});

test('detached subtrees can move between windows without flattening descendants', () => {
  for (const zone of ['nest', 'before', 'after']) {
    const source = build([1, 2, 3], { 2: 1, 3: 2 });
    const target = build([9, 10], { 10: 9 });
    const moved = tree.detachSubtree(source, 1);
    tree.attachSubtreeAsRoot(target, 1, moved.nodes);
    if (zone === 'nest') {
      tree.attachAsLastChild(target, 1, 9);
    } else {
      tree.insertSibling(target, 1, 9, zone);
    }
    assert.deepEqual(tree.preorder(source), []);
    assert.equal(tree.parentOf(target, 3), 2);
    assert.equal(tree.parentOf(target, 2), 1);
    assert.equal(tree.parentOf(target, 1), zone === 'nest' ? 9 : null);
    assert.equal(tree.attachAsLastChild(target, 1, 3), false,
      'a node cannot be moved into its own descendant');
    assert.deepEqual(tree.subtreeIds(target, 1), [1, 2, 3]);
  }
});

test('boundary snap moves a short subtree prefix after a foreign block', () => {
  const state = build([1, 2, 3, 4], { 2: 1, 3: 1 });
  const live = [1, 90, 2, 3, 4];
  const steps = tree.planTopLevelBoundarySnaps(state, live, [1, 2, 3, 4]);
  assert.deepEqual(steps, [
    { tabIds: [1], blockIds: [90], moveTo: 'after-block' },
  ]);
  assert.deepEqual(applySnapSteps(live, steps), [90, 1, 2, 3, 4]);
});

test('boundary snap moves a short subtree suffix before a foreign block', () => {
  const state = build([1, 2, 3, 4], { 2: 1, 3: 1 });
  const live = [1, 2, 90, 3, 4];
  const steps = tree.planTopLevelBoundarySnaps(state, live, [1, 2, 3, 4]);
  assert.deepEqual(steps, [
    { tabIds: [3], blockIds: [90], moveTo: 'before-block' },
  ]);
  assert.deepEqual(applySnapSteps(live, steps), [1, 2, 3, 90, 4]);
});

test('boundary snap puts a tied block after the subtree', () => {
  const state = build([1, 2], { 2: 1 });
  const live = [1, 90, 2];
  const steps = tree.planTopLevelBoundarySnaps(state, live, [1, 2]);
  assert.deepEqual(steps, [
    { tabIds: [2], blockIds: [90], moveTo: 'before-block' },
  ]);
  assert.deepEqual(applySnapSteps(live, steps), [1, 2, 90]);
});

test('boundary snap treats a nested subtree as one top-level subtree', () => {
  const state = build([1, 2, 3, 4, 5], { 2: 1, 3: 2, 4: 2 });
  const live = [1, 2, 3, 90, 4, 5];
  const steps = tree.planTopLevelBoundarySnaps(state, live, [1, 2, 3, 4, 5]);
  assert.deepEqual(steps, [
    { tabIds: [4], blockIds: [90], moveTo: 'before-block' },
  ]);
  assert.deepEqual(applySnapSteps(live, steps), [1, 2, 3, 4, 90, 5]);
});

test('boundary snap resolves multiple blocks independently', () => {
  const state = build([1, 2, 3], { 2: 1, 3: 1 });
  const live = [1, 90, 2, 91, 3];
  const steps = tree.planTopLevelBoundarySnaps(state, live, [1, 2, 3]);
  assert.deepEqual(steps, [
    { tabIds: [1], blockIds: [90], moveTo: 'after-block' },
    { tabIds: [3], blockIds: [91], moveTo: 'before-block' },
  ]);
  assert.deepEqual(applySnapSteps(live, steps), [90, 1, 2, 3, 91]);
});

test('boundary snap leaves blocks already at top-level boundaries alone', () => {
  const state = build([1, 2, 3, 4], { 2: 1, 3: 1 });
  const live = [90, 1, 2, 3, 91, 4, 92];
  assert.deepEqual(tree.planTopLevelBoundarySnaps(state, live, [1, 2, 3, 4]), []);
});

test('boundary snap handles a newly-entered tree root as a foreign block', () => {
  const state = build([1, 2, 3, 4], { 2: 1, 3: 1 });
  const live = [1, 4, 2, 3];
  const steps = tree.planTopLevelBoundarySnaps(state, live, [1, 2, 3, 4]);
  assert.deepEqual(steps, [
    { tabIds: [1], blockIds: [4], moveTo: 'after-block' },
  ]);
  assert.deepEqual(applySnapSteps(live, steps), [4, 1, 2, 3]);
});

test('boundary snap does nothing when the window has only non-tree tabs', () => {
  const state = tree.createWindowState([90, 91]);
  assert.deepEqual(tree.planTopLevelBoundarySnaps(state, [90, 91], []), []);
});

test('displayState reports depth, hidden flags and child counts', () => {
  const state = build([1, 2, 3], { 2: 1, 3: 1 });
  tree.setCollapsed(state, 1, true);
  const display = tree.displayState(state, [1, 2, 3]);
  assert.deepEqual(display.windowTabs, [1, 2, 3]);
  assert.equal(display.tabs[1].hasChildren, true);
  assert.equal(display.tabs[1].collapsed, true);
  assert.equal(display.tabs[1].hiddenCount, 2);
  assert.equal(display.tabs[1].descendantCount, 2);
  assert.equal(display.tabs[2].hidden, true);
  assert.equal(display.tabs[2].depth, 1);
  assert.equal(display.tabs[2].descendantCount, 0);
});

test('isExternalLinkTab distinguishes external links from in-page openings', () => {
  // External link: active tab at end of strip with synchronous pendingUrl and an opener.
  assert.equal(tree.isExternalLinkTab({
    createdPendingUrl: 'https://example.com/',
    active: true,
    index: 3,
    stripLength: 4,
    hasOpener: true,
  }), true);

  // target="_blank" / window.open has no pendingUrl in the synchronous onCreated payload.
  assert.equal(tree.isExternalLinkTab({
    createdPendingUrl: '',
    active: true,
    index: 3,
    stripLength: 4,
    hasOpener: true,
  }), false);

  // Middle-click / Ctrl+click opens in background (active=false).
  assert.equal(tree.isExternalLinkTab({
    createdPendingUrl: 'https://example.com/',
    active: false,
    index: 1,
    stripLength: 4,
    hasOpener: true,
  }), false);

  // Foreground in-page link inserted beside non-last opener is not at the end of the strip.
  assert.equal(tree.isExternalLinkTab({
    createdPendingUrl: 'https://example.com/',
    active: true,
    index: 1,
    stripLength: 4,
    hasOpener: true,
  }), false);

  // New tab page (+ / Ctrl+T) and extension root are handled by their own rules.
  assert.equal(tree.isExternalLinkTab({
    createdPendingUrl: 'chrome://newtab/',
    active: true,
    index: 3,
    stripLength: 4,
    hasOpener: true,
    isNewTab: true,
  }), false);
  assert.equal(tree.isExternalLinkTab({
    createdPendingUrl: 'chrome-extension://id/options.html',
    active: true,
    index: 3,
    stripLength: 4,
    hasOpener: true,
    isExtensionRoot: true,
  }), false);
});

test('decideNewTabPlacement handles external links and keeps in-page links nested', () => {
  // Default (externalLinkIsChild=false): external link goes to root at the end of the strip.
  const stateDefault = build([1, 2, 3, 4], { 2: 1 });
  const defaultPlace = tree.decideNewTabPlacement({
    hasOpener: true,
    openerId: 1,
    externalLink: true,
    externalLinkIsChild: false,
  });
  assert.deepEqual(defaultPlace, { parentId: null, appendAsLastRoot: true });
  tree.attachAsLastChild(stateDefault, 4, defaultPlace.parentId);
  assert.equal(tree.parentOf(stateDefault, 4), null);
  assert.deepEqual(tree.preorder(stateDefault), [1, 2, 3, 4]);

  // Enabled (externalLinkIsChild=true): external link nests as last child of the active opener.
  const stateChild = build([1, 2, 3, 4], { 2: 1 });
  const childPlace = tree.decideNewTabPlacement({
    hasOpener: true,
    openerId: 1,
    externalLink: true,
    externalLinkIsChild: true,
  });
  assert.deepEqual(childPlace, { parentId: 1, appendAsLastRoot: false });
  tree.attachAsLastChild(stateChild, 4, childPlace.parentId);
  assert.equal(tree.parentOf(stateChild, 4), 1);
  assert.deepEqual(tree.preorder(stateChild), [1, 2, 4, 3]);

  // In-page new tab (target="_blank", window.open, middle-click) stays a child regardless of flag.
  for (const externalLinkIsChild of [false, true]) {
    assert.deepEqual(tree.decideNewTabPlacement({
      hasOpener: true,
      openerId: 2,
      externalLink: false,
      externalLinkIsChild,
    }), { parentId: 2, appendAsLastRoot: false });
  }
});
