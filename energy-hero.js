const hero = document.querySelector('.energy-hero');
const video = hero?.querySelector('video');
const button = hero?.querySelector('.energy-hero-toggle');
if (video && button) {
  const lang = document.documentElement.lang.split('-')[0];
  const labels = ({en:['Pause video','Play video'],nl:['Video pauzeren','Video afspelen'],de:['Video pausieren','Video abspielen'],es:['Pausar vídeo','Reproducir vídeo'],ar:['إيقاف الفيديو مؤقتًا','تشغيل الفيديو']})[lang] || ['Pause video','Play video'];
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const mobile = matchMedia('(max-width: 767px)');
  const key = 'nexora-energy-film-v1';
  let state = {};
  try { state = JSON.parse(sessionStorage.getItem(key) || '{}'); } catch {}
  let userPaused = state.paused === true;
  let inView = true;
  let failed = false;
  const update = () => {
    button.textContent = `${video.paused ? '▶' : 'Ⅱ'} ${labels[video.paused ? 1 : 0]}`;
    button.setAttribute('aria-label', labels[video.paused ? 1 : 0]);
  };
  const save = () => { try { sessionStorage.setItem(key, JSON.stringify({paused:userPaused,time:video.currentTime})); } catch {} };
  const canAutoPlay = () => !reduced.matches && !navigator.connection?.saveData && !userPaused && !document.hidden && inView;
  async function play() {
    if (failed) return;
    if (!video.getAttribute('src')) {
      video.src = mobile.matches ? video.dataset.mobile : video.dataset.desktop;
      video.load();
    }
    video.muted = true;
    try { await video.play(); } catch { update(); }
  }
  video.addEventListener('loadedmetadata', () => {
    if (Number.isFinite(state.time) && Number.isFinite(video.duration)) video.currentTime = state.time % video.duration;
    state = {};
  }, {once:true});
  button.hidden = false;
  button.addEventListener('click', () => {
    userPaused = !video.paused;
    if (userPaused) video.pause(); else void play();
    save();
  });
  video.addEventListener('play', update);
  video.addEventListener('pause', update);
  video.addEventListener('error', () => { failed = true; button.hidden = true; });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) { save(); video.pause(); } else if (canAutoPlay()) void play();
  });
  window.addEventListener('pagehide', save);
  reduced.addEventListener('change', () => { if (!canAutoPlay()) video.pause(); else void play(); });
  if ('IntersectionObserver' in window) new IntersectionObserver(([entry]) => {
    inView = entry.isIntersecting;
    if (!inView) video.pause(); else if (canAutoPlay()) void play();
  }).observe(hero);
  if (canAutoPlay()) void play();
  update();
}

import('/request-source.js?v=20261216-source1').then(m=>m.decorateSourceLinks()).catch(()=>{});
