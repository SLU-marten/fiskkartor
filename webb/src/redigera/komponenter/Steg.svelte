<script lang="ts">
  // Stegen i en ny omgång (Red-Omgang): en numrerad lista där steget man är i har aria-current="step"
  // och de som är gjorda har "(klart)" för skärmläsare. Siffran i cirkeln är dold för skärmläsare,
  // eftersom listan redan är numrerad. Linjerna mellan stegen är bara ritade (CSS).
  type Props = { steg: string[]; nu: number };
  let { steg, nu }: Props = $props();
</script>

<ol class="steg" aria-label="Steg">
  {#each steg as text, i (text)}
    {@const nr = i + 1}
    <li class:klart={nr < nu} class:nu={nr === nu} aria-current={nr === nu ? 'step' : undefined}>
      <span class="nr" aria-hidden="true">{#if nr < nu}<svg viewBox="0 0 24 24"><path d="m5 12 5 5 9-10" stroke="currentColor" stroke-width="2.6" fill="none" stroke-linecap="round" stroke-linejoin="round" /></svg>{:else}{nr}{/if}</span>{text}{#if nr < nu}<span class="sr"> (klart)</span>{/if}
    </li>
  {/each}
</ol>

<style>
  .steg {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 8px 12px;
    margin: 0 0 18px;
    padding: 0;
    list-style: none;
    font-size: 0.95rem;
  }
  li {
    display: flex;
    align-items: center;
    gap: 8px;
    color: var(--dampad);
  }
  li + li {
    flex: 1 1 auto;
  }
  li + li::before {
    content: '';
    flex: 1;
    width: 3rem;
    min-width: 24px;
    height: 1px;
    margin-right: 4px;
    background: var(--kortkant);
  }
  li.klart,
  li.nu {
    color: var(--text);
  }
  li.nu {
    font-weight: 500;
  }
  .nr {
    display: flex;
    flex: none;
    align-items: center;
    justify-content: center;
    width: 28px;
    height: 28px;
    box-sizing: border-box;
    border: 1px solid var(--kant);
    border-radius: 50%;
    background: var(--yta);
    color: var(--dampad);
    font-size: 0.875rem;
  }
  .klart .nr {
    border-color: var(--tema);
    background: var(--tema);
    color: #ffffff;
  }
  .nu .nr {
    border: 2px solid var(--tema);
    color: var(--tema);
  }
  .nr svg {
    width: 16px;
    height: 16px;
  }
  .sr {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip-path: inset(50%);
    white-space: nowrap;
  }
</style>
