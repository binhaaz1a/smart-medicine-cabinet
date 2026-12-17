const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {onDocumentCreated, onDocumentUpdated} = require("firebase-functions/v2/firestore");
const {initializeApp} = require("firebase-admin/app");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");
const {getMessaging} = require("firebase-admin/messaging");
const crypto = require("node:crypto");
initializeApp();
const db = getFirestore();
const uid = req => {
  if (!req.auth) throw new HttpsError("unauthenticated", "Login required");
  return req.auth.uid;
};
const hash = code => crypto.createHash("sha256").update(code).digest("hex");
exports.pairCabinet = onCall(async req => {
  const user = uid(req);
  const code = String(req.data.code || "").trim().toUpperCase();
  if (!/^[A-Z0-9]{16}$/.test(code)) throw new HttpsError("invalid-argument", "Invalid code");
  const ref = db.collection("pairCodes").doc(hash(code));
  return db.runTransaction(async tx => {
    const snap = await tx.get(ref);
    if (!snap.exists || snap.data().expiresAt.toMillis() < Date.now())
      throw new HttpsError("not-found", "Invalid or expired code");
    const cabinetId = snap.data().cabinetId;
    const userRef = db.collection("users").doc(user);
    const userSnap = await tx.get(userRef);
    if (userSnap.data()?.cabinetId) throw new HttpsError("failed-precondition", "Already paired");
    tx.set(userRef, {cabinetId}, {merge:true});
    tx.set(db.collection("cabinets").doc(cabinetId), {memberUids:FieldValue.arrayUnion(user)}, {merge:true});
    tx.delete(ref);
    return {cabinetId};
  });
});
async function member(req, cabinetId) {
  const user = uid(req);
  if (typeof cabinetId !== "string" || !/^[a-zA-Z0-9_-]{1,80}$/.test(cabinetId))
    throw new HttpsError("invalid-argument", "Invalid cabinet");
  const snap = await db.collection("users").doc(user).get();
  if (snap.data()?.cabinetId !== cabinetId) throw new HttpsError("permission-denied", "Not a member");
  return user;
}
exports.saveSchedule = onCall(async req => {
  const {cabinetId, items} = req.data;
  await member(req, cabinetId);
  if (!Array.isArray(items) || items.length > 3 || items.some(d =>
    !d || !/^[a-zA-Z0-9_]{1,20}$/.test(d.slot) ||
    typeof d.med !== "string" || !/^[ -~]{1,40}$/.test(d.med) ||
    !/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(d.time) ||
    typeof d.days !== "string" || !/^[1-7]{1,7}$/.test(d.days)))
    throw new HttpsError("invalid-argument", "Invalid schedule");
  if (new Set(items.map(d => d.slot)).size !== items.length ||
      items.some((a,i) => items.slice(i+1).some(b => a.time === b.time && [...a.days].some(d => b.days.includes(d)))))
    throw new HttpsError("invalid-argument", "Duplicate schedule");
  const ref = db.collection("cabinets").doc(cabinetId);
  const version = await db.runTransaction(async tx => {
    const current = await tx.get(ref);
    const version = Math.max(Math.floor(Date.now() / 1000), (current.data()?.scheduleVersion || 0) + 1);
    tx.set(ref, {items, scheduleVersion:version}, {merge:true});
    tx.set(ref.collection("commands").doc(String(version)), {version, items, state:"pending"});
    return version;
  });
  return {version};
});
exports.registerToken = onCall(async req => {
  const user = uid(req);
  const token = req.data.token;
  if (typeof token !== "string" || token.length < 20 || token.length > 4096)
    throw new HttpsError("invalid-argument", "Invalid token");
  await db.collection("users").doc(user).set({tokens:FieldValue.arrayUnion(token)}, {merge:true});
});
async function alert(cabinetId, title, body) {
  const users = await db.collection("users").where("cabinetId", "==", cabinetId).get();
  const tokens = [...new Set(users.docs.flatMap(d => d.data().tokens || []))];
  for (let i=0; i<tokens.length; i+=500) {
    await getMessaging().sendEachForMulticast({tokens:tokens.slice(i,i+500), notification:{title,body}});
  }
}
exports.eventAlert = onDocumentCreated("cabinets/{id}/events/{event}", async e => {
  const d = e.data.data();
  if (["missed","button_override"].includes(d.type))
    await alert(e.params.id, "Cảnh báo tủ thuốc", d.type === "missed" ? "Có liều bị bỏ lỡ." : "Đã dùng nút dự phòng.");
});
exports.statusAlert = onDocumentUpdated("cabinets/{id}", async e => {
  if (e.data.before.data().online === true && e.data.after.data().online === false)
    await alert(e.params.id, "Tủ thuốc mất kết nối", "Kiểm tra kết nối thiết bị.");
});
