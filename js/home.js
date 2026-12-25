// The four strips on the homepage: one open at a time, playing while open.
// The strips themselves are rendered from _data/home_apps.yml.
(function () {
  const row = document.querySelector('.strips');
  const mouse = matchMedia('(hover: hover) and (min-width: 1001px)');
  const narrow = matchMedia('(max-width: 1000px)');
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  let current = null;
  let leaving;

  row.querySelectorAll('.d').forEach(el => {
    const button = el.querySelector('.op');
    const close = el.querySelector('.cl');
    const video = el.querySelector('video');
    const images = [...el.querySelectorAll('.s img')];
    let timer;
    let entering;

    const showImage = i => images.forEach((img, j) => img.classList.toggle('on', i === j));
    const replay = () => { video.currentTime = 0; video.play().catch(() => {}); };

    const strip = {
      open(byMouse) {
        el.classList.add('o');
        el.style.setProperty('--tx', el.querySelector('.tx').offsetHeight + 'px');
        el.classList.toggle('kb', !byMouse);
        button.setAttribute('aria-expanded', 'true');
        if (still.matches) return;
        if (video) {
          replay();
        } else {
          let i = 0;
          timer = setInterval(() => showImage(++i % images.length), 2100);
        }
      },
      close() {
        el.classList.remove('o', 'kb');
        button.setAttribute('aria-expanded', 'false');
        clearTimeout(timer);
        clearInterval(timer);
        if (video) {
          video.pause();
          video.currentTime = 0;
        } else {
          showImage(0);
        }
      },
      closeAndFocus() {
        show(null);
        button.focus({ preventScroll: true });
      }
    };

    if (video) video.addEventListener('ended', () => { timer = setTimeout(replay, 1800); });

    button.addEventListener('click', event => {
      if (current === strip) { strip.closeAndFocus(); return; }
      const byMouse = mouse.matches && event.detail > 0 && event.pointerType !== 'touch';
      show(strip, byMouse);
      if (!byMouse) (el.querySelector('.tx a') || close).focus({ preventScroll: true, focusVisible: event.detail === 0 });
      // Wait for the heights to settle, then bring the open strip into view.
      if (narrow.matches) {
        setTimeout(() => {
          if (current === strip) el.scrollIntoView({ behavior: still.matches ? 'auto' : 'smooth', block: 'nearest' });
        }, 520);
      }
    });
    close.addEventListener('click', strip.closeAndFocus);

    el.addEventListener('pointerenter', event => {
      if (event.pointerType === 'mouse' && mouse.matches) entering = setTimeout(() => show(strip, true), 110);
    });
    el.addEventListener('pointerleave', () => clearTimeout(entering));
  });

  function show(strip, byMouse) {
    clearTimeout(leaving);
    if (strip === current) return;
    if (current) current.close();
    current = strip;
    if (strip) strip.open(byMouse);
  }

  row.addEventListener('pointerenter', () => clearTimeout(leaving));
  row.addEventListener('pointerleave', event => {
    if (event.pointerType === 'mouse' && mouse.matches) leaving = setTimeout(() => show(null), 350);
  });
  document.addEventListener('keydown', event => {
    if (event.key === 'Escape' && current) current.closeAndFocus();
  });
})();
