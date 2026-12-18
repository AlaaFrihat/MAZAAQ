(() => {
  const ar = document.documentElement.dir === 'rtl';
  const bar = document.getElementById('bar-notification');
  if (bar) {
    new MutationObserver(() => {
      for (const note of bar.querySelectorAll('.bar-notification:not([role])')) {
        const error = note.classList.contains('error');
        note.setAttribute('role',error?'alert':'status');
        const close = note.querySelector('.close');
        if (!close) continue;
        close.tabIndex = 0;
        close.setAttribute('role','button');
        close.setAttribute('aria-label',ar?'إغلاق':'Close');
        close.onkeydown = e => {
          if (e.key === 'Enter' || e.key === ' ') {e.preventDefault(); close.click();}
        };
        note.onfocusin = () => note.dispatchEvent(new MouseEvent('mouseover',{bubbles:true}));
      }
    }).observe(bar,{childList:true});
  }
  const copy = document.querySelector('[data-copy-code]');
  if (copy) copy.onclick = async () => {
    try {
      await navigator.clipboard.writeText(copy.dataset.copyCode);
      displayBarNotification(ar?'تم نسخ كود الخصم ABAQ10':'Discount code ABAQ10 copied','success',4000);
    } catch {
      displayBarNotification(ar?'انسخ الكود يدويًا ABAQ10':'Copy the code manually — ABAQ10','warning',6000);
    }
  };
})();
window.abaqConfirm = function(action) {
  const ar = document.documentElement.dir === 'rtl';
  const labels = {
    address:['حذف هذا العنوان؟','Delete this address?'],
    account:['طلب حذف حسابك؟','Request account deletion?'],
    order:['إلغاء هذا الطلب؟','Cancel this order?'],
    wishlist:['حذف قائمة المفضلة هذه؟','Delete this wishlist?'],
    connection:['إزالة ربط هذا الحساب؟','Disconnect this account?']
  };
  const title = labels[action][ar?0:1];
  if (!window.HTMLDialogElement) return Promise.resolve(window.confirm(title));
  return new Promise(resolve => {
    const dialog = document.createElement('dialog');
    dialog.className = 'abaq-confirm';
    dialog.setAttribute('aria-labelledby','abaq-question');
    dialog.innerHTML = '<h2 id="abaq-question"></h2><form method="dialog"><button value="back" autofocus></button><button value="accept"></button></form>';
    dialog.querySelector('h2').textContent = title;
    dialog.querySelector('[value=back]').textContent = ar?'تراجع':'Go back';
    dialog.querySelector('[value=accept]').textContent = ar?'تأكيد':'Confirm';
    dialog.onclose = () => {
      dialog.remove();
      resolve(dialog.returnValue === 'accept');
    };
    document.body.append(dialog);
    dialog.showModal();
  });
};
