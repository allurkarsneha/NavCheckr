// One-time admin-claim tool. Uses Application Default Credentials — NO
// service-account JSON download and NO public callable endpoint.
//
// Setup (once):
//   gcloud auth application-default login
//   gcloud config set project <your-firebase-project-id>
//
// Grant admin:
//   node scripts/set-admin.mjs <UID>
// Revoke admin:
//   node scripts/set-admin.mjs <UID> --revoke
//
// The user must sign out/in (or the app calls getIdTokenResult(true)) for the
// claim to take effect. UID is required as an argument (never hardcoded).

import {initializeApp, applicationDefault} from "firebase-admin/app";
import {getAuth} from "firebase-admin/auth";

const uid = process.argv[2];
const revoke = process.argv.includes("--revoke");

if (!uid || uid.startsWith("--")) {
  console.error("Usage: node scripts/set-admin.mjs <UID> [--revoke]");
  process.exit(1);
}

initializeApp({credential: applicationDefault()});

try {
  await getAuth().setCustomUserClaims(uid, revoke ? {} : {admin: true});
  console.log(`admin=${!revoke} set for ${uid}`);
  process.exit(0);
} catch (err) {
  console.error("Failed:", err?.message ?? err);
  process.exit(1);
}
