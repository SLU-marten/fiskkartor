<script lang="ts">
  // En fråga innan något försvinner: en modal <dialog> med rollen alertdialog, rubriken som namn och
  // texten som beskrivning. Fokus går till knappen som behåller allt som det är. Escape är samma som
  // att svara nej.
  import { onMount } from 'svelte';

  type Props = {
    rubrik: string;
    text: string;
    /** Det som försvinner, till exempel filernas namn. */
    lista?: string[];
    ja: string;
    nej: string;
    onja: () => void;
    onnej: () => void;
  };
  let { rubrik, text, lista = [], ja, nej, onja, onnej }: Props = $props();

  let dialog: HTMLDialogElement;
  let nejKnapp: HTMLButtonElement;
  const id = $props.id();
  let svar: 'ja' | 'nej' = 'nej';
  onMount(() => {
    dialog.showModal();
    nejKnapp.focus();
  });
  function svara(s: 'ja' | 'nej') {
    svar = s;
    dialog.close();
  }
</script>

<dialog bind:this={dialog} role="alertdialog" aria-labelledby="{id}-rubrik" aria-describedby="{id}-text" onclose={() => (svar === 'ja' ? onja() : onnej())}>
  <h2 id="{id}-rubrik">{rubrik}</h2>
  <p id="{id}-text">{text}</p>
  {#if lista.length}
    <ul>
      {#each lista as rad (rad)}<li>{rad}</li>{/each}
    </ul>
  {/if}
  <div class="knappar">
    <button type="button" class="knapp" onclick={() => svara('ja')}>{ja}</button>
    <button type="button" class="knapp primar" bind:this={nejKnapp} onclick={() => svara('nej')}>{nej}</button>
  </div>
</dialog>

<style>
  dialog {
    width: min(32rem, calc(100vw - 2rem));
    box-sizing: border-box;
    padding: 1.5rem;
    border: 1px solid var(--kortkant);
    border-radius: 4px;
    background: var(--yta);
    color: var(--text);
  }
  dialog::backdrop {
    background: rgb(34 34 34 / 55%);
  }
  dialog[open] {
    display: flex;
    flex-direction: column;
    gap: 0.75rem;
  }
  h2 {
    margin: 0;
    font-size: 1.375rem;
    font-weight: 500;
  }
  p,
  ul {
    margin: 0;
  }
  ul {
    padding-left: 1.2rem;
    overflow-wrap: anywhere;
  }
  .knappar {
    display: flex;
    flex-wrap: wrap;
    justify-content: flex-end;
    gap: 0.75rem;
  }
</style>
