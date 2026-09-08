/*
 * Public, client-safe deployment configuration.
 * Production identifiers are configured, but download links stay disabled
 * until each public listing is independently verified.
 */
globalThis.MOYEO_LINK_CONFIG = Object.freeze({
  appleAppStoreId: "6791827980",
  appleListingVerified: false,
  googlePlayPackageName: "com.beomseok.moyeo",
  googlePlayListingVerified: false,
});
