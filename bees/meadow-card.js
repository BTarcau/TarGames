/* Bee Kingdom meadow card, painted style: returns the card's HTML. Styles are in meadow-card.css.
   Needs cards.js (the meadow) and art.js (the small icons) loaded first.

     BeeCard.meadow(meadow, { width: 240, small: false, base: '' })

   width: card width in px (everything scales with it). small: hides power and flavor, for the row of
   meadows on a phone. base: path from the page to the bees/ folder ('' inside bees/, '../bees/' from design/). */
(function (root) {
  'use strict';

  const CELL = '<svg class="cell" viewBox="0 0 17 19" aria-hidden="true"><polygon points="8.5,1 16,5.25 16,13.75 8.5,18 1,13.75 1,5.25" fill="rgba(250,243,226,.85)" stroke="#8a7245" stroke-width="1.3"/></svg>';
  const PTS = '<svg viewBox="0 0 39 44" aria-hidden="true"><polygon points="19.5,2 37,12 37,32 19.5,42 2,32 2,12" fill="#e9c35c" stroke="#a57d24" stroke-width="2.2" stroke-linejoin="round"/><polygon points="19.5,5.6 33.8,13.8 33.8,30.2 19.5,38.4 5.2,30.2 5.2,13.8" fill="none" stroke="#f6dc8e" stroke-width="1" stroke-linejoin="round" opacity=".8"/></svg>';

  function meadow(m, opts) {
    const o = Object.assign({ width: 240, small: false, base: '' }, opts);
    const I = root.BeeArt.I;
    const len = m.trackLen || 3, isN = m.res === 'N', dance = m.track === 'dance', how = dance ? 'Waggle Dance' : 'Buzz';
    const cls = 'bkm' + (o.small ? ' small' : '') + (isN ? '' : ' P') + (dance ? '' : ' buzz');
    return `<article class="${cls}" style="--w:${o.width}px" aria-label="${m.name}, ${isN ? 'Nectar' : 'Pollen'} meadow, claimed by ${how}">
    <img class="pic" src="${o.base}${m.painting}" alt="" loading="lazy" onerror="this.closest('.bkm').classList.add('nopic');this.remove()">
    <span class="wait">Painting on its way</span>
    <div class="fade"></div>
    <div class="side l">
      <span class="pts" title="Points">${PTS}<b>${m.points ?? '?'}</b></span>
      <span class="seal" title="Gives ${isN ? 'Nectar' : 'Pollen'}">${isN ? I.nectar(16, '#fff') : I.pollen(16, '#fff')}</span>
      <span class="num">${String(m.num).padStart(2, '0')}</span>
    </div>
    <div class="side r">
      <div class="track" title="Claim track: ${len} steps, then the ${how} claims it">
        <span class="how">${dance ? I.dance(16, '#6b4f8f') : I.buzz(16, '#2f7a52')}</span>${CELL.repeat(len)}
      </div>
      <small>${how}</small>
    </div>
    <div class="foot">
      <h2>${m.name}</h2><i>${m.latin}</i>
      <div class="power">${m.power ? m.power : 'Power · from the original #' + m.num}</div>
      <p class="flavor">${m.flavor}</p>
    </div>
  </article>`;
  }

  root.BeeCard = { meadow };
})(window);
