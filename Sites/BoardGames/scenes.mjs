// Original, cropped teaching diagrams. Each has an equivalent localized figcaption.
const rows = (n, fn) => Array.from({length: n}, (_, i) => fn(i)).join('')
function gradient(id, a, b) {
  return `<radialGradient id="${id}" cx=".3" cy=".2" r=".82">
    <stop stop-color="${a}"/><stop offset="1" stop-color="${b}"/>
  </radialGradient>`
}
function stone(x, y, id, r = 25) {
  return `<circle cx="${x+2}" cy="${y+5}" r="${r}" fill="#24191c" opacity=".4"/>
    <circle cx="${x}" cy="${y}" r="${r}" fill="url(#${id})"/>`
}
function grid(x, y, spacing) {
  return rows(10, i => `<path d="M${x + i*spacing} 0v240M0 ${y+i*spacing}h360" stroke="#65310d" opacity=".55" stroke-width="2"/>`)
}
function scene(color, image) {
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 360 240">
    <defs>
      <linearGradient id="surface" x2=".8" y2="1"><stop stop-color="${color[0]}"/><stop offset="1" stop-color="${color[1]}"/></linearGradient>
      ${gradient('black', '#526271', '#0f1720')}
      ${gradient('ivory', '#fffef9', '#ead5a3')}
      ${gradient('red', '#ff916e', '#d63a32')}
      ${gradient('aqua', '#90f5ed', '#00a7a9')}
      ${gradient('gold', '#fff89e', '#ec9a19')}
    </defs>
    <path fill="url(#surface)" d="M0 0h360v240H0z"/>
    ${image}
  </svg>`
}
function disk(x, y, label, color) {
  return `${stone(x, y, 'ivory', 32)}
    <circle cx="${x}" cy="${y}" r="28" stroke="${color}" fill="none" stroke-width="2"/>
    <text x="${x}" y="${y+12}" fill="${color}" text-anchor="middle" font-size="34" font-family="serif" font-weight="bold">${label}</text>`
}
function tile(x,y,label,red) {
  return `<g transform="translate(${x} ${y})">
    <rect x="-41" y="-19" width="82" height="52" rx="8" fill="#112d28"/>
    <rect x="-41" y="-26" width="82" height="52" rx="8" fill="${red?'#af3128':'#f7e6bb'}"/>
    <rect x="-36" y="-21" width="72" height="42" rx="5" opacity=".6" fill="none" stroke="${red?'#faded4':'#83410a'}"/>
    <text text-anchor="middle" y="10" fill="${red?'#fff1cd':'#202721'}" font-family="serif" font-size="28" font-weight="bold">${label}</text>
  </g>`
}
export const scenes = {
  gomoku: scene(['#ffdda2', '#e4a55a'], `
    <g transform="rotate(-9 180 120)">
      <path d="M-30 -40h415v320h-415z" fill="url(#surface)"/>
      ${rows(8,i=>`<path d="M${-60+i*60} -40v320M-30 ${-60+i*60}h420" stroke="#774720" stroke-width="2" opacity=".7"/>`)}
      ${[0,1,2,3,4].map(i=>stone(60+60*i,120,'black')).join('')}
      ${[[120,60],[180,60],[240,180],[60,180]].map(([x,y])=>stone(x,y,'ivory')).join('')}
      <circle cx="180" cy="120" r="15" fill="none" stroke="#ffd676" stroke-width="4"/>
    </g>`),
  go: scene(['#f6ce8f','#d89243'], `
    ${grid(0,0,60)}
    ${stone(180,120,'ivory')}
    ${[[120,120],[180,60],[240,120]].map(([x,y])=>stone(x,y,'black')).join('')}
    <circle cx="180" cy="180" r="24" fill="#fff7df" stroke="#085748" stroke-width="4" stroke-dasharray="7 3"/>
    <path d="M169 180h22m-11-11v22" stroke="#085748" stroke-width="5"/>`),
  xiangqi: scene(['#f7ac76','#e87d49'], `
    ${grid(12,35,56)}
    ${disk(68,147,'炮','#bf3316') + disk(180,147,'卒','#142231') + disk(292,147,'車','#142231')}
    <path d="M68 101 Q180 -36 287 92" fill="none" stroke="#7f2310" stroke-width="6" stroke-dasharray="10 6"/>
    <path d="M266 90l29 13-7-31Z" fill="#7f2310"/>`),
  checkers: scene(['#236f8e','#0c3e56'], `
    ${rows(7,i=>rows(8,j=>`<circle cx="${(j-1)*60+60-(i%2)*30}" cy="${i*52+16}" r="17" stroke="#78bace" stroke-width="2" fill="#123b50"/>`))}
    ${stone(90,172,'gold') + stone(150,172,'aqua') + stone(240,120,'red')}
    ${stone(90,68,'red') + stone(300,120,'gold') + stone(30,172,'aqua') + stone(180,16,'gold')}
    <path d="M107 145Q150 97 201 160 M195 158Q172 87 244 70" fill="none" stroke="#ffda83" stroke-width="5" stroke-dasharray="9 5"/>
    <path d="M246 60l14 9-15 11Z" fill="#ffdb71"/>
    <g stroke="#ffda83" stroke-width="4" fill="none">
      <circle cx="210" cy="172" r="17"/><circle cx="270" cy="68" r="17"/>
    </g>`),
  junqi: scene(['#618558','#204637'], `
    <path d="M0 54h360M0 185h360M78 0v240M282 0v240" stroke="#132b28" stroke-width="18" stroke-dasharray="3 6" opacity=".8"/>
    <path d="M0 50h360M0 58h360M0 181h360M0 189h360M74 0v240M82 0v240M278 0v240M286 0v240" stroke="#c2cfa2" stroke-width="2"/>
    ${tile(78,185,'工兵',true) + tile(282,54,'地雷',false)}
    <path d="M78 145V54h144" fill="none" stroke="#ffce66" stroke-width="6"/>
    <path d="M213 44l19 10-19 10Z" fill="#ffce66"/>`),
  chess: scene(['#ede3c8','#cfbc99'], `
    ${rows(4,y=>rows(3,x=>`<path d="M${120*x+(y%2)*60} ${y*60}h60v60h-60z" fill="#374568"/>`))}
    <path d="M150 174V90h43" stroke="#9f341d" stroke-width="10" fill="none"/>
    <path d="M150 174V90h43" stroke="#ffbb56" stroke-width="5" fill="none"/>
    <path d="M187 78l19 12-19 12Z" fill="#ffbb56" stroke="#9f341d" stroke-width="3"/>
    <circle cx="210" cy="90" r="25" stroke="#ffcc70" fill="none" stroke-width="3"/>
    <g transform="translate(119 166)" stroke="#152238" stroke-width="3" fill="#fff6dc" stroke-linejoin="round">
      <path d="M8 65q1-14 18-25L33 26l-9 5-6 11-14-4 3-12 9-9 3-14 8 7c24 4 23 27 26 55Z"/>
      <path d="M5 64h50v8H5z"/>
      <circle cx="20" cy="21" r="1.3" fill="#152238"/>
    </g>`)
}
