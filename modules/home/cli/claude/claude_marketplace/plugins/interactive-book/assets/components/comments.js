// A "+" button in the margin of each chapter paragraph opens the comment composer.
Book.ready(async function () {
  const comments = await Book.use('comments');
  if (!comments) return;
  document.querySelectorAll('.chapter > p').forEach(p => {
    const b = document.createElement('button');
    b.type = 'button'; b.className = 'c-btn'; b.textContent = '+';
    b.setAttribute('aria-label', 'Comment on this paragraph');
    b.addEventListener('click', () => comments.openComposer({ element: p }).catch(() => {}));
    p.prepend(b);
  });
});
