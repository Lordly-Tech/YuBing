const shots = [
  ['shelf', '专辑架', 'Cover Flow 专辑架，中央是 EXO 的 XOXO'],
  ['player', '正在播放', '鱼饼正在播放 Die For You'],
  ['library', '音乐库', '六首导入的本地音乐'],
  ['lyrics', '同步歌词', '双语歌词与同步进度'],
];
const controls = document.querySelector('.controls');
const phone = document.querySelector('.phone');
const cover = document.querySelector('#cover');
const disc = document.querySelector('.vinyl');
const current = document.querySelector('#current');
const reduce = matchMedia('(prefers-reduced-motion: reduce)');
let position = 0;
let touch;
function slide(step) {
  position += step;
  const [file, name, alt] = shots[((position % shots.length) + shots.length) % shots.length];
  disc.style.rotate = `${position * 50}deg`;
  cover.src = `assets/${file}.webp`;
  phone.href = cover.src;
  cover.alt = alt;
  current.textContent = name;
  if (!reduce.matches) cover.animate([{ opacity: 0.55 }, { opacity: 1 }], { duration: 280 });
}
controls.hidden = false;
controls.querySelectorAll('button').forEach((button) => {
  button.addEventListener('click', () => slide(Number(button.dataset.step)));
});
document.querySelector('.display').addEventListener('keydown', (event) => {
  if (event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return;
  if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight') return;
  event.preventDefault();
  slide(event.key === 'ArrowLeft' ? -1 : 1);
});
cover.addEventListener(
  'touchstart',
  (event) => {
    touch = event.touches.length === 1 ? event.touches[0] : null;
  },
  { passive: true },
);
cover.addEventListener('touchcancel', () => {
  touch = null;
});
cover.addEventListener(
  'touchend',
  (event) => {
    if (!touch) return;
    const { clientX, clientY } = event.changedTouches[0];
    const dx = clientX - touch.clientX;
    if (Math.abs(dx) > Math.max(42, Math.abs(clientY - touch.clientY))) {
      if (event.cancelable) event.preventDefault();
      slide(dx < 0 ? 1 : -1);
    }
    touch = null;
  },
  { passive: false },
);

const dialog = document.querySelector('dialog');
const preview = dialog.querySelector('img');
if (dialog.showModal) {
  for (const link of document.querySelectorAll('.phone, .gallery a, .tablet')) {
    link.addEventListener('click', (event) => {
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
      event.preventDefault();
      preview.src = link.href;
      preview.alt = link.querySelector('img').alt;
      dialog.showModal();
    });
  }
  dialog.addEventListener('click', (event) => {
    if (event.target !== preview) dialog.close();
  });
}
