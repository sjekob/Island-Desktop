import ClockWidget from './ClockWidget.vue'
import TimerWidget from './TimerWidget.vue'
import NotesWidget from './NotesWidget.vue'
import ClipboardWidget from './ClipboardWidget.vue'
import InboxWidget from './InboxWidget.vue'
import DeviceWidget from './DeviceWidget.vue'
import MusicWidget from './MusicWidget.vue'
import VolumeWidget from './VolumeWidget.vue'
import AiWidget from './AiWidget.vue'

// To add a widget: make a component, add it here and add its id to WIDGET_IDS in stores/settings.js.
export const WIDGETS = {
  clock: { id: 'clock', title: 'Clock', icon: 'clock', component: ClockWidget },
  music: { id: 'music', title: 'Now Playing', icon: 'music', component: MusicWidget },
  volume: { id: 'volume', title: 'Volume Mixer', icon: 'volume', component: VolumeWidget },
  ai: { id: 'ai', title: 'AI Tokens', icon: 'spark', component: AiWidget },
  timer: { id: 'timer', title: 'Focus Timer', icon: 'timer', component: TimerWidget },
  notes: { id: 'notes', title: 'Notes', icon: 'note', component: NotesWidget },
  clipboard: { id: 'clipboard', title: 'Clipboard', icon: 'clipboard', component: ClipboardWidget },
  inbox: { id: 'inbox', title: 'Inbox', icon: 'bell', component: InboxWidget },
  device: { id: 'device', title: 'Device', icon: 'device', component: DeviceWidget },
}
