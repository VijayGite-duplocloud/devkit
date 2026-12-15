import { Routes } from '@angular/router';
import { DepHardDemoComponent } from './dep-hard-demo.component';

// What the host lazy-loads (manifest frontend.remote.exposedModule = './Extension'). The export must be named Extension.
export const Extension: Routes = [{ path: '', component: DepHardDemoComponent }];
