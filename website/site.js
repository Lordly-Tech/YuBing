const shots = [
  ['shelf', '专辑架', 'Cover Flow 专辑架，中央是 The Weeknd 的 Starboy'],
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

const gallery = document.querySelector('.gallery');
const navigation = document.querySelector('.gallery-nav');
const originals = [...gallery.children];
let cards = originals;
const deviceButtons = document.querySelectorAll('.device-picker button');
const screens = {
  duo: new Set(['shelf','player','library','lyrics','queue','discover','editor','batch','timer','songs','filter','watch-action']),
  tablet: new Set(['shelf','player','library','lyrics','album','artist','queue','discover','editor','batch','timer','timing']),
};
function selectDevice(device) {
  for (const button of deviceButtons) button.setAttribute('aria-pressed', String(button.dataset.device === device));
  gallery.dataset.device = device;
  cards = device === 'phone' ? originals : originals.flatMap((original) => {
    const key = original.querySelector('img').getAttribute('src').replace(/^assets\/(phone-)?|\.webp$/g, '');
    if (!screens[device].has(key)) return [];
    const card = original.cloneNode(true);
    const image = card.querySelector('img');
    const file = device === 'tablet' && key === 'player' ? 'ipad'
      : device === 'tablet' && key === 'shelf' ? 'tablet-playing-shelf' : `${device}-${key}`;
    image.src = `assets/${file}.webp`;
    card.querySelector('a').href = image.src;
    if (device === 'tablet' && key === 'shelf') image.alt = 'iPad 双排 Cover Flow 专辑架';
    return [card];
  });
  gallery.replaceChildren(...cards);
  gallery.scrollLeft = 0;
  updateGallery();
}
for (const button of deviceButtons) button.addEventListener('click', () => selectDevice(button.dataset.device));
document.querySelector('.gallery-tools').hidden = false;
const [previous, next] = navigation.querySelectorAll('button');
const counter = navigation.querySelector('span');
function updateGallery() {
  const bounds = gallery.getBoundingClientRect();
  const visible = cards.filter((card) => {
    const { left, right, width } = card.getBoundingClientRect();
    return Math.min(right, bounds.right) - Math.max(left, bounds.left) >= width / 2;
  });
  previous.disabled = gallery.scrollLeft <= 1;
  next.disabled = gallery.scrollLeft >= gallery.scrollWidth - gallery.clientWidth - 1;
  if (!visible.length) return;
  const first = cards.indexOf(visible[0]) + 1;
  const last = cards.indexOf(visible.at(-1)) + 1;
  counter.textContent = `${first < last ? `${first}–` : ''}${last} / ${cards.length}`;
}
function browse(direction) {
  const left = gallery.scrollLeft;
  const end = gallery.scrollWidth - gallery.clientWidth;
  const snaps = cards.map((card) => card.offsetLeft - cards[0].offsetLeft);
  const target = direction === 1 ? snaps.find((x) => x > left + 1)
    : direction === -1 ? snaps.reverse().find((x) => x < left - 1) : undefined;
  gallery.scrollTo({ left: target ?? (direction > 0 ? end : 0), behavior: reduce.matches ? 'instant' : 'smooth' });
}
navigation.hidden = false;
navigation.querySelectorAll('button').forEach((button) => {
  button.addEventListener('click', () => browse(Number(button.dataset.move)));
});
gallery.addEventListener('scroll', updateGallery, { passive: true });
window.addEventListener('resize', updateGallery);
updateGallery();
gallery.addEventListener('keydown', (event) => {
  if (event.target !== gallery || !['ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(event.key)) return;
  event.preventDefault();
  browse({ ArrowLeft: -1, ArrowRight: 1, Home: -cards.length, End: cards.length }[event.key]);
});
let drag;
gallery.addEventListener('dragstart', (event) => event.preventDefault());
gallery.addEventListener('pointerdown', (event) => {
  if (event.pointerType !== 'mouse' || event.button !== 0) return;
  drag = { x: event.clientX, left: gallery.scrollLeft, id: event.pointerId };
});
gallery.addEventListener('pointermove', (event) => {
  if (!drag || drag.id !== event.pointerId) return;
  const dx = drag.x - event.clientX;
  if (!gallery.hasPointerCapture(drag.id)) {
    if (Math.abs(dx) < 6) return;
    gallery.setPointerCapture(drag.id);
    gallery.classList.add('dragging');
  }
  gallery.scrollLeft = drag.left + dx;
});
function endDrag(event) {
  if (drag?.id !== event.pointerId) return;
  drag = null;
  gallery.classList.remove('dragging');
}
window.addEventListener('pointerup', endDrag);
window.addEventListener('pointercancel', endDrag);

const dialog = document.querySelector('dialog');
const preview = dialog.querySelector('img');
if (dialog.showModal) {
  document.addEventListener('click', (event) => {
    const link = event.target.closest('.phone, .gallery a, .tablet');
    if (!link || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    preview.src = link.href;
    preview.alt = link.querySelector('img').alt;
    dialog.showModal();
  });
  dialog.addEventListener('click', (event) => {
    if (event.target !== preview) dialog.close();
  });
}
