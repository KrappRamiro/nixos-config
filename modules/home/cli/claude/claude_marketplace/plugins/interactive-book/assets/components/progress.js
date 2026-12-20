// "Mark chapter as read": stores progress/<chapter id> for /book-sync to read back.
Book.ready(async function () {
  const db = await Book.use('db');
  if (!db) return;
  const user = await Book.use('user');
  // null means the platform said nothing, so the button stays and a refused write decides.
  if (user && await user.can('data.write') === false) return;

  const read = new Set();
  try {
    const snap = await db.collection('progress').get();
    snap.docs.forEach(d => { const v = d.data(); if (v && v.read) read.add(d.id); });
  } catch (e) { /* Unread buttons still work. */ }

  document.querySelectorAll('.chapter').forEach(section => {
    const b = document.createElement('button');
    b.type = 'button'; b.className = 'mark-read';
    const show = done => { b.textContent = done ? 'Read' : 'Mark chapter as read'; b.disabled = done; };
    show(read.has(section.id));
    b.addEventListener('click', async () => {
      show(true);
      try {
        await db.collection('progress').doc(section.id).set({ read: true, at: Date.now() });
      } catch (e) { show(false); }
    });
    Book.chapterBar(section).append(b);
  });
});
