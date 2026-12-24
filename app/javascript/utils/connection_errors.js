// Says so when a save or a tap never reached the server, or it broke down.
// Turbo writes both to the console only: an edit looked saved when it was not,
// and an error page took the place of a form with everything typed into it.
//
// The toast is rendered by the server into a template
// (layouts/shared/_connection_error.html.erb), so its texts are translated.
// Page visits are left alone: Turbo reloads the page, which shows what is wrong.

const TAP_TO_REQUEST_MS = 1000;
const SIGN_IN_PATH = "/sessions/new";
const PROBE_TIMEOUT_MS = 3000;

let lastClick = Number.NEGATIVE_INFINITY;
const submitters = new WeakMap();
const tappedFrames = new WeakSet();

// Forms and frames the server has not answered yet, with the reason. The fields
// of an operation are forms of their own: saving one leaves the others unsaved.
const failed = new Map();
let retrying = null;

const isForm = (target) => target instanceof HTMLFormElement;

// Only frames somebody asked for: others load on their own, in the background.
const isTappedFrame = (target) => tappedFrames.has(target);

document.addEventListener(
  "click",
  () => {
    lastClick = performance.now();
  },
  { capture: true },
);

document.addEventListener("turbo:before-fetch-request", ({ target }) => {
  if (target.localName !== "turbo-frame") return;

  if (performance.now() - lastClick < TAP_TO_REQUEST_MS) {
    tappedFrames.add(target);
  } else {
    tappedFrames.delete(target);
  }
});

document.addEventListener("turbo:submit-start", ({ target, detail }) => {
  submitters.set(target, {
    submitter: detail.formSubmission.submitter,
    saves: !detail.formSubmission.isSafe,
  });
});

document.addEventListener("turbo:fetch-request-error", async ({ target }) => {
  if (!isForm(target) && !isTappedFrame(target)) return;

  fail(target, (await signedOut()) ? "signedOut" : "offline");
});

// Handled here, an error leaves the form or the frame as it was.
document.addEventListener("turbo:before-fetch-response", (event) => {
  const { target, detail } = event;
  if (!isForm(target) && !isTappedFrame(target)) return;

  const { statusCode, redirected, location, contentType } =
    detail.fetchResponse;
  const inFrame = target.closest("turbo-frame");

  if (inFrame && redirected && location.pathname === SIGN_IN_PATH) {
    event.preventDefault();
    fail(target, "signedOut");
  } else if (
    statusCode >= 500 &&
    !contentType?.startsWith("text/vnd.turbo-stream.html")
  ) {
    event.preventDefault();
    fail(target, "serverError");
  } else if (failed.delete(target) && target !== retrying) {
    showFailed();
  }
});

// One at a time: Turbo drops a save still on its way when the same frame sends another.
document.addEventListener("turbo:submit-end", ({ target, detail }) => {
  if (target !== retrying) return;

  retrying = null;
  if (detail.success) setTimeout(retryNext);
});

function retryNext() {
  const [form] = unsavedForms();
  if (!form) return showFailed();

  retrying = form;
  const { submitter } = submitters.get(form);
  form.requestSubmit(submitter?.isConnected ? submitter : null);
}

function unsavedForms() {
  for (const target of failed.keys()) {
    if (!target.isConnected) failed.delete(target);
  }
  return [...failed.keys()].filter(isForm);
}

function fail(target, reason) {
  failed.delete(target);
  failed.set(target, reason);
  retrying = null;
  showFailed();
}

// Cloudflare Access answers a request without a valid session with a redirect to
// its login page on another domain. To fetch that looks just like no connection,
// so ask again without following it. The header makes Access answer 401 instead.
async function signedOut() {
  try {
    const response = await fetch("/up", {
      cache: "no-store",
      redirect: "manual",
      signal: AbortSignal.timeout(PROBE_TIMEOUT_MS),
      headers: { "X-Requested-With": "XMLHttpRequest" },
    });
    return response.type === "opaqueredirect" || response.status === 401;
  } catch {
    return false;
  }
}

function hide() {
  document.getElementById("connection-error-toast")?.remove();
}

// The latest unsaved form, or else the latest frame that did not open.
function showFailed() {
  hide();
  const target = unsavedForms().at(-1) ?? [...failed.keys()].at(-1);
  const template = document.getElementById("connection-error");
  if (!target || !template) return;

  const reason = failed.get(target);
  const toast = template.content.firstElementChild.cloneNode(true);
  toast.id = "connection-error-toast";

  const key = `${submitters.get(target)?.saves ? "unsaved" : "unopened"}-${reason}`;
  for (const message of toast.querySelectorAll("[data-connection-error]")) {
    message.hidden = message.dataset.connectionError !== key;
  }

  const retry = toast.querySelector("[data-connection-retry]");
  const signIn = toast.querySelector("[data-connection-sign-in]");
  retry.hidden = reason === "signedOut" || !isForm(target);
  signIn.hidden = reason !== "signedOut";

  // Gone from the dialog by the time the click gets there, the toast would pass
  // for a click outside, which closes the dialog.
  toast.addEventListener("click", (event) => event.stopPropagation());
  signIn.addEventListener("click", () => window.location.reload());
  retry.addEventListener("click", () => {
    hide();
    retryNext();
  });

  host().append(toast);
}

// Everything behind an open dialog is out of reach, so the toast goes into it.
function host() {
  const dialog = [...document.querySelectorAll("dialog:modal")].at(-1);
  return (
    dialog?.querySelector('[data-ds--dialog-target="content"]') ??
    dialog ??
    document.getElementById("notification-tray")
  );
}
