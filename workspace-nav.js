export function mountWorkspaceLink(){
 if(window.self!==window.top||location.pathname.endsWith('/workspace.html'))return;
 for(const nav of document.querySelectorAll('header nav')){
  if(nav.querySelector('[data-workspace-link]'))continue;
  const a=document.createElement('a');a.href='workspace.html';a.textContent='Nexora workspace';a.dataset.workspaceLink='';nav.prepend(a);
 }
}
