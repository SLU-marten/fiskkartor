<script lang="ts">
  // Bandet överst (Red-Kartor): SLU:s logotyp, "Fiskkartor" och "Redigering på den här datorn", länkarna
  // Kartor och Arter, antalet ändringar som inte är skickade och knappen "Skicka till webbplatsen".
  // Före första inställningen finns bara namnet, eftersom det inte finns något att skicka eller visa.
  import logotyp from '../../assets/slu-logotyp-vit.png';
  import type { Lage } from '../api';
  import { lank, type Vy } from '../rutt';
  import { ejSkickade } from '../text';

  type Props = { lage: Lage | null; vy: Vy; onskicka: () => void };
  let { lage, vy, onskicka }: Props = $props();

  const installt = $derived(!!lage?.installningar);
  // Kartvyerna (en karta, ny karta, ny omgång, ändra flera) hör till Kartor.
  const iArter = $derived(vy === 'arter');
  const iKartor = $derived(installt && vy !== 'arter' && vy !== 'installningar');

  function hoppa(e: MouseEvent) {
    e.preventDefault();
    document.getElementById('innehall')?.focus();
  }
</script>

<header class="band">
  <a class="hopp" href="#innehall" onclick={hoppa}>Hoppa till innehållet</a>
  <img class="logotyp" src={logotyp} alt="SLU, Sveriges lantbruksuniversitet" />
  <div class="namnrad">
    <span class="namn">Fiskkartor</span>
    <span class="undertext">Redigering på den här datorn</span>
  </div>
  {#if installt}
    <nav aria-label="Redigering">
      <a href={lank('kartor')} aria-current={iKartor ? 'page' : undefined}>Kartor</a>
      <a href={lank('arter')} aria-current={iArter ? 'page' : undefined}>Arter</a>
    </nav>
    <div class="hoger">
      <span class="antal" role="status">{ejSkickade(lage?.ejSkickade ?? 0)}</span>
      <button type="button" class="skicka" id="skicka-knapp" onclick={onskicka}
        ><svg aria-hidden="true" viewBox="0 0 24 24"
          ><path d="M12 16V4M6 10l6-6 6 6M4 20h16" stroke="currentColor" stroke-width="2" fill="none" stroke-linecap="round" stroke-linejoin="round" /></svg
        >Skicka till webbplatsen</button
      >
    </div>
  {/if}
</header>

<style>
  /* Bandet som i portalen: Havsvik med fiskmönstret, 64 px högt som i skissen. */
  .band {
    position: relative;
    z-index: 10;
    display: flex;
    align-items: center;
    gap: 6px;
    height: 64px;
    box-sizing: border-box;
    padding: 0 2rem 0 0;
    background: var(--tema) url('../../assets/arter/monster-sidhuvud.svg') 0 0 / auto 100% repeat-x;
    color: #ffffff;
  }
  .band :focus-visible {
    outline-color: #ffffff;
  }
  .logotyp {
    display: block;
    height: 64px;
    width: auto;
  }
  .namnrad {
    display: flex;
    flex-direction: column;
    line-height: 1.15;
  }
  .namn {
    font-size: 1.3rem;
    font-weight: 500;
  }
  .undertext {
    font-size: 0.875rem;
  }
  nav {
    display: flex;
    gap: 1.5rem;
    margin-left: 2.5rem;
  }
  nav a {
    padding: 4px 0;
    border-bottom: 2px solid transparent;
    color: #ffffff;
    text-decoration: none;
  }
  nav a:hover {
    border-bottom-color: rgb(255 255 255 / 60%);
  }
  nav a[aria-current='page'] {
    border-bottom-color: #ffffff;
  }
  .hoger {
    display: flex;
    align-items: center;
    gap: 1rem;
    margin-left: auto;
    font-size: 0.95rem;
  }
  .skicka {
    display: inline-flex;
    align-items: center;
    gap: 0.5rem;
    min-height: 40px;
    padding: 0 1rem;
    border: 1px solid #ffffff;
    border-radius: 4px;
    background: #ffffff;
    color: var(--tema);
    font-size: 0.95rem;
    cursor: pointer;
  }
  .skicka:hover {
    background: var(--markering);
    color: var(--tema-mork);
  }
  .skicka svg {
    width: 18px;
    height: 18px;
  }
  .hopp {
    position: absolute;
    left: 0.5rem;
    top: 0.5rem;
    z-index: 20;
    padding: 0.5rem 0.75rem;
    background: var(--yta);
    color: var(--tema);
    border: 2px solid var(--tema);
    border-radius: 4px;
    transform: translateY(-200%);
  }
  .hopp:focus {
    transform: none;
  }
</style>
