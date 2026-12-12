// بوصلة أجاد — يحفظ إجابات الموظفين في هذا الجدول ويعطي لوحة أجاد البيانات
// غيّر كلمة السر هنا قبل النشر
const ADMIN_PASS = 'CHANGE_ME';
const SHEET = 'الإجابات';
const HEAD = ['المعرف','آخر تحديث','الاسم','الرقم الوظيفي','الإدارة','موقع العمل','المسمى الوظيفي','الفئة الوظيفية','الخبرة','الدور القيادي','دورات بأولوية عالية','دورات بأولوية متوسطة','الساعات المقترحة','طريقة التدريب','الوقت المناسب','أكبر تحدٍّ','يتمنى يتعلم','يقدر يدرّب في','البيانات الكاملة'];

function sheet_() {
  const ss = SpreadsheetApp.getActiveSpreadsheet();
  let sh = ss.getSheetByName(SHEET);
  if (!sh) {
    sh = ss.insertSheet(SHEET);
    sh.appendRow(HEAD);
    sh.setFrozenRows(1);
    sh.setRightToLeft(true);
    sh.getRange(1, 1, 1, HEAD.length).setFontWeight('bold').setBackground('#231f4e').setFontColor('#ffffff');
  }
  return sh;
}
function out_(o) {
  return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON);
}
function doGet() { return out_({ ok: true, msg: 'بوصلة أجاد تعمل' }); }

function doPost(e) {
  try {
    const b = JSON.parse(e.postData.contents);
    if (b.action === 'save') return out_(save_(b));
    if (b.action === 'list') {
      if (String(b.pass) !== ADMIN_PASS) return out_({ ok: false, error: 'كلمة السر غير صحيحة' });
      return out_(list_());
    }
    return out_({ ok: false, error: 'طلب غير معروف' });
  } catch (err) {
    return out_({ ok: false, error: String(err) });
  }
}

function save_(b) {
  const id = String(b.id || '').slice(0, 40);
  if (!/^e[a-z0-9]+$/.test(id)) return { ok: false, error: 'معرف غير صالح' };
  const d = b.data || {}, L = b.labels || {};
  const cut = (v, n) => String(v == null ? '' : v).slice(0, n || 500);
  const row = [id, new Date(), cut(d.name, 80), cut(d.emp, 30), cut(L.dept), cut(d.site), cut(d.title, 120), cut(L.fam), cut(L.level), cut(L.lead),
    cut(b.hi, 2000), cut(b.md, 2000), Number(b.hours) || 0, cut(d.mode), cut(d.time), cut(d.challenge, 1000), cut(d.wish, 1000), cut(d.teach, 300),
    JSON.stringify(d).slice(0, 45000)];
  const lock = LockService.getScriptLock();
  lock.waitLock(20000);
  try {
    const sh = sheet_();
    const n = sh.getLastRow();
    let at = 0;
    if (n > 1) {
      const ids = sh.getRange(2, 1, n - 1, 1).getValues();
      for (let i = 0; i < ids.length; i++) if (ids[i][0] === id) { at = i + 2; break; }
    }
    if (at) sh.getRange(at, 1, 1, row.length).setValues([row]);
    else sh.appendRow(row);
  } finally { lock.releaseLock(); }
  return { ok: true };
}

function list_() {
  const sh = sheet_();
  const n = sh.getLastRow();
  if (n < 2) return { ok: true, rows: [] };
  const v = sh.getRange(2, 1, n - 1, HEAD.length).getValues();
  const rows = [];
  v.forEach(r => { try { const d = JSON.parse(r[HEAD.length - 1]); d.id = r[0]; rows.push(d); } catch (e) {} });
  return { ok: true, rows: rows };
}
