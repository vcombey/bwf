const menu = document.querySelector('.library details');
const narrow = matchMedia('(max-width: 48rem)');
function sizeMenu() {
  if (menu) menu.open = !narrow.matches;
}
sizeMenu();
narrow.addEventListener('change', sizeMenu);
