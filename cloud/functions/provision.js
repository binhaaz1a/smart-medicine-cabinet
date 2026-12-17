// Run locally with Application Default Credentials or GOOGLE_APPLICATION_CREDENTIALS.
const {initializeApp, applicationDefault} = require("firebase-admin/app");
const {getFirestore, Timestamp} = require("firebase-admin/firestore");
const crypto = require("node:crypto");
const id = process.argv[2];
if (!id || !/^[a-zA-Z0-9_-]{1,80}$/.test(id) || !process.env.GCLOUD_PROJECT) {
  console.error("Set GCLOUD_PROJECT and run node provision.js cabinet01"); process.exit(1);
}
initializeApp({credential:applicationDefault(), projectId:process.env.GCLOUD_PROJECT});
const code = crypto.randomBytes(8).toString("hex").toUpperCase();
const digest = crypto.createHash("sha256").update(code).digest("hex");
getFirestore().collection("pairCodes").doc(digest).set({
  cabinetId:id, expiresAt:Timestamp.fromMillis(Date.now()+3600000)
}).then(() => console.log("Mã liên kết (hết hạn sau 1 giờ):",code)).catch(e => {
  console.error(e.message); process.exitCode=1;
});
