// Typsnitten enligt SLU:s profil, från Fontsource (inga anrop till Google), som i portalen.
import '@fontsource/roboto-condensed/400.css';
import '@fontsource/roboto-condensed/500.css';
import '../stil.css';
import { mount } from 'svelte';
import App from './App.svelte';

mount(App, { target: document.getElementById('app')! });
