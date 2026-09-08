const TOKEN_PATTERN = /^[A-Za-z0-9_-]{22}$/;
const NATIVE_SCHEME = "com.beomseok.moyeo";
const CANONICAL_PATH = "/invite/";
const APPLE_ID_PATTERN = /^[0-9]{6,15}$/;
const ANDROID_PACKAGE_PATTERN = /^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$/;

export function isValidInviteToken(value) {
  return typeof value === "string" && TOKEN_PATTERN.test(value);
}

export function resolveInviteToken(input) {
  let url;
  try {
    url = input instanceof URL ? input : new URL(input);
  } catch {
    return null;
  }

  const queryTokens = url.searchParams.getAll("token");
  const canonicalPath = url.pathname === CANONICAL_PATH || url.pathname === "/invite";
  if (canonicalPath && queryTokens.length === 1) {
    return isValidInviteToken(queryTokens[0]) ? queryTokens[0] : null;
  }
  if (queryTokens.length > 0 || url.search || url.hash) return null;

  const legacyMatch = url.pathname.match(/^\/(?:trips\/)?invite\/([A-Za-z0-9_-]{22})\/?$/);
  return legacyMatch?.[1] ?? null;
}

export function buildNativeInviteUrl(token) {
  if (!isValidInviteToken(token)) return null;
  return `${NATIVE_SCHEME}://trips/invite/${encodeURIComponent(token)}`;
}

export function canonicalInviteUrl(token, origin = "https://moyeo-invite.pages.dev") {
  if (!isValidInviteToken(token)) return null;
  const url = new URL(CANONICAL_PATH, origin);
  url.searchParams.set("token", token);
  return url.href;
}

export function detectPlatform({ userAgent = "", platform = "", maxTouchPoints = 0 } = {}) {
  if (/Android/i.test(userAgent)) return "android";
  if (/iPhone|iPad|iPod/i.test(userAgent)) return "ios";
  if (/Mac/i.test(platform) && maxTouchPoints > 1) return "ios";
  return "unknown";
}

export function getStoreDestination(platform, config = {}) {
  if (
    platform === "ios" &&
    config.appleListingVerified === true &&
    APPLE_ID_PATTERN.test(config.appleAppStoreId ?? "")
  ) {
    return {
      label: "App Store에서 다운로드",
      url: `https://apps.apple.com/app/id${config.appleAppStoreId}`,
    };
  }
  if (
    platform === "android" &&
    config.googlePlayListingVerified === true &&
    ANDROID_PACKAGE_PATTERN.test(config.googlePlayPackageName ?? "")
  ) {
    const id = encodeURIComponent(config.googlePlayPackageName);
    return {
      label: "Google Play에서 다운로드",
      url: `https://play.google.com/store/apps/details?id=${id}`,
    };
  }
  return null;
}

export async function copyInviteCode(token, clipboard) {
  if (!isValidInviteToken(token) || typeof clipboard?.writeText !== "function") return false;
  try {
    await clipboard.writeText(token);
    return true;
  } catch {
    return false;
  }
}

function renderStoreAction(element, platform, config) {
  const destination = getStoreDestination(platform, config);
  if (destination) {
    const anchor = document.createElement("a");
    anchor.className = "action-button action-button--secondary";
    anchor.href = destination.url;
    anchor.rel = "external noopener";
    anchor.replaceChildren(...element.childNodes);
    anchor.querySelector("span").textContent = destination.label;
    element.replaceWith(anchor);
    return;
  }

  element.disabled = true;
  const platformName = platform === "ios" ? "App Store" : platform === "android" ? "Google Play" : "앱 스토어";
  element.querySelector("span").textContent = `${platformName} 등록 준비 중`;
}

function renderInvalid(validView, invalidView) {
  validView.hidden = true;
  invalidView.hidden = false;
  document.title = "유효하지 않은 초대 | Moyeo";
}

export function initializePage({ location = globalThis.location, navigator = globalThis.navigator } = {}) {
  const validView = document.querySelector("[data-valid-view]");
  const invalidView = document.querySelector("[data-invalid-view]");
  if (!validView || !invalidView) return;

  const token = resolveInviteToken(location.href);
  if (!token) {
    renderInvalid(validView, invalidView);
    return;
  }

  invalidView.hidden = true;
  validView.hidden = false;

  const code = document.querySelector("[data-invite-code]");
  const appLink = document.querySelector("[data-open-app]");
  const copyButton = document.querySelector("[data-copy]");
  const feedback = document.querySelector("[data-copy-feedback]");
  const storeAction = document.querySelector("[data-store-action]");

  code.textContent = token;
  appLink.href = buildNativeInviteUrl(token);

  const currentPlatform = detectPlatform({
    userAgent: navigator.userAgent,
    platform: navigator.platform,
    maxTouchPoints: navigator.maxTouchPoints,
  });
  renderStoreAction(storeAction, currentPlatform, globalThis.MOYEO_LINK_CONFIG ?? {});

  copyButton.addEventListener("click", async () => {
    const copied = await copyInviteCode(token, navigator.clipboard);
    copyButton.dataset.state = copied ? "success" : "error";
    copyButton.setAttribute("aria-label", copied ? "초대 코드 복사됨" : "초대 코드 복사 실패, 다시 시도");
    feedback.dataset.tone = copied ? "success" : "error";
    feedback.textContent = copied ? "초대 코드를 복사했어요." : "복사하지 못했어요. 코드를 길게 눌러 복사해 주세요.";
  });
}

if (typeof document !== "undefined") {
  initializePage();
}
