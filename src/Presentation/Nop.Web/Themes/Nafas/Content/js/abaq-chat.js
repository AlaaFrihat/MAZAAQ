(() => {
  const root = document.querySelector('.abaq-chat');
  if (!root) return;
  const find = s => root.querySelector(s);
  const launch = find('.abaq-launch'), hello = find('.abaq-hello'), panel = find('section');
  const log = find('[role=log]'), form = find('form'), input = find('input[name=query]');
  const arabic = root.dataset.ar === 'yes';
  try {
    if (!document.documentElement.classList.contains('html-login-page') && !sessionStorage.getItem('abaq-welcome')) {
      hello.hidden = false;
      sessionStorage.setItem('abaq-welcome','1');
      setTimeout(() => hello.hidden = true, 8500);
    }
  } catch {}
  function toggle(open) {
    hello.hidden = true;
    panel.hidden = !open;
    find(".scent-shade").hidden = !open;
    document.body.classList.toggle("scent-open",open);
    document.querySelector(".master-wrapper-page").inert = open;
    launch.setAttribute('aria-expanded',String(open));
    (open ? input : launch).focus();
  }
  launch.onclick = () => toggle(panel.hidden);
  hello.onclick = e => e.target.closest('button') ? hello.hidden = true : toggle(true);
  for (const b of root.querySelectorAll('.chat-heading button,.scent-shade')) b.onclick = () => toggle(false);
  const initial = [...log.children];
  find(".chat-heading button:last-child").onclick = () => {
    toggle(false);
    log.replaceChildren(...initial);
    latest=[];
    input.value="";
    activeRequest?.abort();
  };
  panel.onkeydown = e => {
    if (e.key === 'Escape') {toggle(false);return;}
    if (e.key !== 'Tab') return;
    const tabs = [...panel.querySelectorAll('button:not(:disabled),a[href],input:not([type=hidden])')].filter(el=>el.offsetWidth);
    const last = tabs.at(-1);
    if (e.shiftKey && e.target===tabs[0]) {e.preventDefault();last.focus();}
    else if (!e.shiftKey && e.target===last) {e.preventDefault();tabs[0].focus();}
  };
  const local = (a,b) => arabic ? a : b;
  const node = (parent,tag,text,cls) => {
    const el = document.createElement(tag);
    if (text) el.textContent=text;
    if (cls) el.className=cls;
    parent.append(el);
    return el;
  };
  function send(text) {
    if (busy) return;
    input.value=text;
    form.requestSubmit();
  }
  function choices(options) {
    const row=node(log,'div','','scent-options');
    for (const [label,action] of options) node(row,'button',label).onclick=action;
    log.scrollTop=log.scrollHeight;
  }
  let latest=[], activeRequest;
  let scentDetails;
  async function compare(items) {
    if(!items.length){
      bubble(local('اطلب ترشيحات أولًا، ثم اضغط مقارنة العطور.','Request recommendations first, then select Compare.'));
      families();return;
    }
    const loading=bubble(local('بجهّز مقارنة العطور…','Preparing comparison…'));
    let metadata;
    try{
      scentDetails ??= fetch('/Themes/Nafas/Content/js/scent-details.json').then(r=>{if(!r.ok)throw Error();return r.json();});
      metadata=await scentDetails;
    }catch{
      scentDetails=null;
      loading.textContent=local('تعذّر تحميل النوتات. حاول ثانية.','Could not load notes. Try again.');return;
    }
    loading.remove();
    const norm=s=>s.normalize('NFKC').trim().toLowerCase();
    const records=items.map(p=>{
      const d=metadata.find(d=>norm(d.name)===norm(p.name));
      return {...p,notes:d?.notes||[],labels:(arabic?d?.notesAr:d?.notes)||[],family:d?.family};
    });
    const familiesMap={
      'filter-coffee':local('قهوة الفلتر','Filter coffee'),'espresso-beans':local('محاصيل الإسبريسو','Espresso beans'),
      'arabic-coffee':local('القهوة العربية','Arabic coffee'),'brewing-gear':local('أدوات التحضير','Brewing gear')
    };
    const absent=local('غير متوفر في بيانات المتجر','Not listed in our catalog');
    const section=node(log,'div','','scent-comparison');
    section.setAttribute('role','region');
    section.setAttribute('aria-label',local('مقارنة المحاصيل','Coffee comparison'));
    node(section,'h3',local('قارن واختَر قهوتك','Compare your coffees'));
    node(section,'div',local('مقارنة الخيارات المعروضة حاليًا. الأسعار بالدينار الأردني.','Comparing the currently displayed coffees. Prices are in JOD.'),'compare-intro');
    const viewport=node(section,'div','','compare-scroll');
    viewport.tabIndex=0;viewport.setAttribute('role','region');
    viewport.setAttribute('aria-label',local('جدول المقارنة، مرّر أفقياً لعرض كل الخيارات','Comparison table. Scroll horizontally to view all coffees.'));
    const table=node(viewport,'table');
    node(table,'caption',local('السعر والإيحاءات والفروقات بين المحاصيل','Prices, flavor notes and differences'));
    const tr=node(node(table,'thead'),'tr');
    node(tr,'th',local('التفاصيل','Details')).scope='col';
    records.forEach(p=>{
      const th=node(tr,'th');th.scope='col';
      const a=node(th,'a');a.href=p.url;
      const img=node(a,'img');img.src=p.image;img.alt='';img.loading='lazy';
      node(a,'span',p.name).dir='auto';
    });
    const body=node(table,'tbody');
    const row=(title,render)=>{
      const tr=node(body,'tr');node(tr,'th',title).scope='row';
      records.forEach((p,i)=>render(node(tr,'td'),p,i));
    };
    const tags=(cell,values)=>{
      if(!values.length){cell.textContent=absent;return;}
      const group=node(cell,'div','','compare-notes');
      values.forEach(v=>node(group,'span',v).dir='auto');
    };
    row(local('السعر','Price'),(c,p)=>{node(c,'b',Number.parseFloat(p.price).toLocaleString('en')+' JOD').dir='ltr';});
    row(local('القسم','Category'),(c,p)=>c.textContent=familiesMap[p.family]||absent);
    row(local('الإيحاءات المسجّلة','Flavor notes'),(c,p)=>tags(c,p.labels));
    row(local('ما يميّزه بينهم','What sets it apart'),(c,p)=>{
      const unique=p.notes.map((n,i)=>({note:n,label:p.labels[i]})).filter(n=>!records.some(o=>o!==p&&o.notes.some(v=>norm(v)===norm(n.note))));
      if(!p.notes.length)c.textContent=absent;
      else if(!unique.length)c.textContent=local('نوتاته المسجّلة مشتركة مع الخيارات الأخرى.','Its listed notes are shared with other options.');
      else tags(c,unique.map(n=>n.label));
    });
    const lowest=Math.min(...records.map(p=>Number.parseFloat(p.price)));
    row(local('متى تختاره؟','Why choose it?'),(c,p,i)=>{
      const reasons=[];
      if(i===0)reasons.push(local('الأقرب لوصفك ضمن هذه المجموعة','Closest to your description in this selection'));
      if(Number.parseFloat(p.price)===lowest)reasons.push(local('الأقل سعرًا بين هذه الخيارات','Lowest price in this selection'));
      if(!reasons.length)reasons.push(local('إذا كنت تفضّل نوتاته المختلفة بالأعلى','If you prefer its distinctive notes listed above'));
      c.textContent=reasons.join(local('، ',' · '));
    });
    row(local('اختَر المنتج','Choose coffee'),(c,p)=>{
      const view=node(c,'a',local('تفاصيل المنتج','View product'),'compare-view');view.href=p.url;
      const add=node(c,'button',local('أضف للسلة','Add to bag'),'compare-add');
      add.type='button';add.onclick=()=>AjaxCart.addproducttocart_catalog('/addproducttocart/catalog/'+p.id+'/1/1');
    });
    const tip=node(section,'div','','compare-advice');
    node(tip,'strong',local('كيف تختار؟','How to decide'));
    const cheapest=records.filter(p=>Number.parseFloat(p.price)===lowest).map(p=>p.name).join(local(' أو ',' or '));
    node(tip,'div',local('لأقرب تطابق مع وصفك، ابدأ بـ ','For the closest match to your description, start with ')+records[0].name+local('. ولأقل تكلفة، اختر ','. For the lowest price, choose ')+cheapest+'.');
    node(section,'small',local('الإيحاءات من بيانات المحمصة، وقد تختلف حسب درجة الطحن وطريقة التحضير.','Flavor notes are from our roastery catalog and may vary by grind and brew method.'));
    section.scrollIntoView({block:'start',behavior:'instant'});
  }
  function families() {
    choices([local('فلتر فاكهي','Fruity filter'),local('إسبريسو شوكولاتة','Chocolate espresso'),local('قهوة عربية بالهيل','Cardamom Arabic coffee'),local('أدوات V60','V60 brewing gear')].map(s=>[s,()=>send(local('أريد قهوة ','I want coffee: ')+s)]));
  }
  for (const b of root.querySelectorAll('.chat-topics button')) b.onclick = () => {
    if (busy) return;
    bubble(b.textContent.trim(),true);
    switch(b.dataset.topic){
      case 'compare':return compare(latest);
      case 'learn':bubble(local('قهوة الفلتر خفيفة وفاكهية، والإسبريسو غني وقوامه ثقيل، والقهوة العربية أصيلة بالهيل والزعفران. أي نوع تحب تجرّب؟','Filter roasts are bright and fruity, espresso is rich and bold, and Arabic coffee is warm with cardamom. Which would you try?'));break;
      case 'gift':
        bubble(local('كم ميزانية الهدية بالدينار؟','What is your gift budget in JOD?'));
        return choices([15,30,50].map(n=>[n+' JOD',()=>send(local('هدية قهوة بحدود ','A coffee gift under ')+n+' JOD')]));
      default:bubble(local('أي نكهات بتفضّل؟ اختر أو صف لي طريقة التحضير والميزانية.','Which flavors do you like? Pick one or describe your brew method and budget.'));
    }
    families();
  };
  function carousel(products,query) {
    const frame=node(log,'div','','scent-frame');
    const strip=node(frame,'div','','scent-strip');
    let page=0;
    const pages=Math.ceil(products.length/3);
    const pager=node(frame,'div','','scent-pager');
    const dots=node(pager,'div','','scent-dots');
    const count=node(pager,'span','','scent-count');
    function draw(n){
      page=(n+pages)%pages;
      count.textContent=local('المجموعة ','Selection ')+(page+1)+local(' من ',' of ')+pages;
      latest=products.slice(page*3,page*3+3);
      strip.replaceChildren();
      for(const p of latest){
        const card=node(strip,'article');
        const link=node(card,'a');
        link.href=p.url;
        const img=node(link,'img');img.src=p.image;img.alt='';
        const houses=['MAZAAQ','Hario','Chemex','Fellow','Baratza','Timemore'];
        const house=houses.find(h=>p.name.startsWith(h+' '));
        link.setAttribute('aria-label',p.name);
        if(house) node(link,'span',house,'scent-maker').dir='ltr';
        let name=house?p.name.slice(house.length).trim():p.name;
        if(house && name.startsWith(house+' ')) name=name.slice(house.length).trim();
        node(link,'strong',name).dir='auto';
        const buy=node(card,'div','','scent-buy');
        const price=node(buy,'b','','scent-price'); price.dir='ltr';
        node(price,'span',Number.parseFloat(p.price).toLocaleString('en',{maximumFractionDigits:3}));
        node(price,'small',local('د.أ','JOD'));
        for (const [kind,label] of [[1,local('أضف للسلة','Add to cart')],[2,local('أضف للمفضلة','Save to wishlist')]]){
          const btn=node(buy,'button',kind===2?'♡':'',kind===2?'scent-save':'scent-bag');
          if(kind===1) node(btn,'span',local('أضف للسلة','Add to bag'));
          btn.title=label;btn.setAttribute('aria-label',label+' '+p.name);
          btn.onclick=()=>AjaxCart.addproducttocart_catalog('/addproducttocart/catalog/'+p.id+'/'+kind+'/1');
        }
      }
      [...dots.children].forEach((d,i)=>d.setAttribute('aria-current',String(i===page)));
    }
    if(pages>1){
      for(let i=0;i<pages;i++){
        const dot=node(dots,'button');dot.setAttribute('aria-label',local('عرض مجموعة ','Show selection ')+(i+1));dot.onclick=()=>draw(i);
      }
    }
    draw(0);
    const actions=[[local('مقارنة العطور','Compare'),()=>compare(products.slice(page*3,page*3+3))],
      [local('تحديد ميزانية','Set budget'),()=>{input.value=query.replace(/[0-9٠-٩]+\s*(?:JOD|دينار|دنانير)?/ig,'').trim()+local(' بحدود ',' under ');input.focus();}]];
    if(pages>1)actions.unshift([local('اقتراح خيارات أخرى','More ideas'),()=>draw(page+1)]);
    choices(actions);
  }
  function bubble(text, mine=false) {
    const p = document.createElement('p');
    p.dir = 'auto';
    p.textContent = text;
    if (mine) p.className = 'mine';
    log.append(p);
    log.scrollTop = log.scrollHeight;
    return p;
  }
  let busy = false;
  form.onsubmit = async e => {
    e.preventDefault();
    const raw = input.value.trim();
    if (!raw || busy) return;
    const ar = /[ء-ي]/.test(raw) || (arabic && !/[a-z]/i.test(raw));
    const t = (a,b) => ar ? a : b;
    const data = new FormData(form);
    input.value = '';
    bubble(raw,true);
    const q = raw.toLowerCase().normalize('NFKC').replace(/[ً-ْـ]/g,'').replace(/[أإآ]/g,'ا')
      .replace(/[٠-٩]/g,c=>String(c.charCodeAt(0)-1632)).replace(/[،,.!?؟]/g,' ').trim();
    const reply = (a,b,url) => {
      const p = bubble(t(a,b));
      if (url) {
        const link = document.createElement('a');
        link.href = url;
        link.textContent = t('افتح الصفحة','View page');
        p.append(link);
        log.scrollTop = log.scrollHeight;
      }
    };
    const greeting = q.match(/^(?:و?السلام عليكم(?: ورحمة الله(?: وبركاته)?)?|مرحبا+|مرحبه|مرحبتي?ن|اهلا+(?: وسهلا)?|اهلين|هلا والله|هلا+|سلام|حياك الله|يا هلا|كيف الحال|السلام عليكو|يسعد مساك|صباح (?:الخير|النور)|مساء (?:الخير|النور)|كيفك|هاي|hello|hi|hey|good (?:morning|evening|afternoon))(?= |$)/);
    if (/مقارن|قارن|compare|comparison/.test(q)) return compare(latest);
    if (greeting) {
      reply(q.startsWith('السلام')?'وعليكم السلام ورحمة الله! كيف بقدر أساعدك بقهوة مَذاق؟':'يا هلا فيك بمَذاق! شو حاب تعرف عن محاصيلنا؟','Hello and welcome to MAZAAQ! How can I help you with our coffee?');
      if (!q.slice(greeting[0].length).trim()) return;
    }
    if (/^(شكرا|يسلمو|يعطيك العافية|thanks|thank you)/.test(q)) return reply('العفو، نورت مَذاق!','You’re welcome!');
    if (/توصيل|شحن|delivery|shipping/.test(q)) return reply('التوصيل داخل الأردن ٣ دنانير، ومجاني للطلبات من ١٠٠ دينار.','Delivery in Jordan costs 3 JOD and is free on orders from 100 JOD.');
    if (/كوبون|خصم|discount|coupon/.test(q)) return reply('جرّب MAZAAQ10 لخصم ١٠٪ أو MAZAAQ5 لخصم ٥ دنانير في السلة.','Try MAZAAQ10 for 10% off or MAZAAQ5 for 5 JOD off in the cart.','/cart');
    if (/فاتور|طلباتي|my orders|invoice/.test(q)) return reply('بتلاقي تفاصيل طلباتك والفواتير بحسابك.','Check your orders and invoices in your account.','/order/history');
    if (/دخول|حسابي|login|log in|sign in/.test(q)) return reply('سجّل دخولك بالبريد وكلمة المرور.','Sign in with your email and password.','/login');
    if (/سلة|السله|اشتري|cart|checkout/.test(q)) return reply('أضف القهوة للسلة، وبعدها افتح السلة لإتمام الطلب.','Add a coffee to your cart, then open the cart to check out.','/cart');
    if (/وين.*(قهوة|اقسام)|كل القهوة|all coffee/.test(q)) return reply('تصفّح كل المحاصيل واختار درجة التحميص والسعر المناسبين.','Browse all coffees and filter by roast level and price.','/coffee');
    if (/تخزين|احفظ|store coffee|storage/.test(q)) return reply('احفظ البن في عبوة محكمة الإغلاق بعيدًا عن الشمس والرطوبة والحرارة.','Keep beans in an airtight container away from sunlight, heat and humidity.');
    const budget = q.match(/(?:ميزانيتي|بحدود|اقل من|تحت|under|budget|up to)\s*(\d+)|(\d+)\s*(?:دينار|دنانير|jod)/);
    const cap = budget && Number(budget[1] || budget[2]);
    if (!/قهوة|قهوه|بن|فلتر|اسبريسو|عربية|هيل|زعفران|تحميص|شوكولاتة|توت|كراميل|مطحنة|ابريق|أداة|اداة|هدية|coffee|roast|filter|v60|espresso|arabic|cardamom|chocolate|berry|caramel|kettle|grinder|gift/.test(q))
      return reply('اختصاصي قهوة مَذاق وخدمات المتجر فقط. اسألني مثلًا عن قهوة فلتر فاكهية أو إسبريسو أو التوصيل.','I only help with MAZAAQ coffee and store services. Try asking about filter coffee, espresso, or delivery.');
    if (raw.length < 3) return;
    busy = true;
    activeRequest = new AbortController();
    find('button[type=submit]').disabled = true;
    const waiting = bubble(t('بدور على خيارات مناسبة…','Looking for matches…'));
    data.set('language',ar?'ar':'en');
    if (/فلتر|v60|chemex|filter/i.test(q)) data.set("category","filter-coffee");
    else if (/اسبريسو|إسبريسو|espresso/i.test(q)) data.set("category","espresso-beans");
    else if (/عرب|هيل|زعفران|arabic|qahwa/i.test(q)) data.set("category","arabic-coffee");
    else if (/أداة|اداة|ابريق|مطحنة|ميزان|gear|kettle|grinder|dripper/i.test(q)) data.set("category","brewing-gear");
    if (cap) data.set('budget',cap);
    try {
      const res = await fetch(form.action,{method:'POST',body:data,signal:AbortSignal.any([activeRequest.signal,AbortSignal.timeout(95000)])});
      const result = await res.json();
      if (!res.ok) throw new Error();
      waiting.textContent = result.products.length ? t('هاي أقرب خيارات لذوقك:','My picks for you:') : result.message;
      if(result.products.length) carousel(result.products,raw);
    } catch { waiting.textContent = t('تعذّر جلب الترشيحات، جرّب بعد شوي.','Could not load recommendations. Try again shortly.'); }
    finally { busy=false; find('button[type=submit]').disabled=false; log.scrollTop=log.scrollHeight; }
  };
})();







