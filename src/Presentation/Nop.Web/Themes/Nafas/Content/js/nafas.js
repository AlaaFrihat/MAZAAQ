(() => {
  'use strict';
  for (const finder of document.querySelectorAll('.nafas-finder')) {
    const form = finder.querySelector('form');
    const status = finder.querySelector('.finder-status');
    const results = finder.querySelector('.finder-results');
    const button = form.querySelector('button[type=submit]');
    const ar = finder.dataset.language === 'ar';
    form.addEventListener('submit', async event => {
      event.preventDefault();
      if (!form.reportValidity()) return;
      button.disabled = true;
      status.classList.remove('error');
      status.textContent = ar ? 'عم نقارن تفضيلاتك بمحاصيل مَذاق… قد يستغرق التشغيل الأول دقيقة.' : 'Matching your preferences with MAZAAQ coffees… The first request may take a minute.';
      results.replaceChildren();
      const controller = new AbortController();
      const timeout = setTimeout(() => controller.abort(), 100000);
      try {
        const payload = new FormData(form);
        payload.set('language', ar ? 'ar' : 'en');
        const response = await fetch(form.action, { method: 'POST', body: payload, signal: controller.signal, headers: { 'X-Requested-With': 'XMLHttpRequest' } });
        let data;
        try { data = await response.json(); } catch { throw new Error(ar ? 'تعذّر إكمال الطلب. حدّث الصفحة وحاول مرة ثانية.' : 'Could not complete the request. Refresh the page and try again.'); }
        if (!response.ok) throw new Error(data.message || (ar ? 'المساعد غير متاح الآن.' : 'The assistant is unavailable.'));
        status.textContent = data.message;
        for (const product of data.products) {
          const link = document.createElement('a'); link.className = 'finder-result'; link.href = product.url;
          const image = document.createElement('img'); image.src = product.image; image.alt = product.name; image.loading = 'lazy'; image.width = 70; image.height = 85;
          const details = document.createElement('div');
          const name = document.createElement('h3'); name.textContent = product.name;
          const reason = document.createElement('p'); reason.textContent = product.reason;
          const price = document.createElement('strong'); price.textContent = product.price;
          details.append(name, reason, price); link.append(image, details); results.append(link);
        }
      } catch (error) {
        status.classList.add('error');
        status.textContent = error.name === 'AbortError'
          ? (ar ? 'المساعد أخذ وقتًا أطول من المتوقع. جرّب مرة ثانية أو تصفّح المجموعات.' : 'The assistant took longer than expected. Try again or browse the collections.')
          : error.message;
      } finally { clearTimeout(timeout); button.disabled = false; }
    });
  }
})();
