using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Text;
using System.Windows.Forms;

namespace MicMiniSettings
{
    internal static class Fmt
    {
        // signed number with a Russian decimal comma, e.g. "+3,0" / "-66" / "0,0"
        public static string Signed(double v, string pattern)
        {
            if (Math.Abs(v) < 0.05) v = 0;
            string s = Math.Abs(v).ToString(pattern, CultureInfo.InvariantCulture).Replace('.', ',');
            return v < 0 ? "\u2212" + s : v > 0 ? "+" + s : s;
        }

        public static string Db(double v) { return Signed(v, "0.0") + " дБ"; }
    }

    internal sealed class MainForm : Form
    {
        private static readonly Color Ink = Color.FromArgb(32, 33, 36);
        private static readonly Color Muted = Color.FromArgb(112, 117, 121);
        private static readonly Color Ok = Color.FromArgb(30, 118, 60);
        private static readonly Color Warn = Color.FromArgb(158, 104, 0);
        private static readonly Color Bad = Color.FromArgb(196, 48, 40);
        private static readonly Color Link = Color.FromArgb(24, 88, 148);

        private const string HelpText =
            "Это окно управляет обработкой микрофона (Equalizer APO). Изменения сохраняются сразу\n" +
            "и действуют во всех программах: Zoom, Discord, диктофоне, браузере.\n" +
            "\n" +
            "Микрофон выбирается в списке сверху. При выборе приложение само подключает обработку\n" +
            "к выбранному микрофону и ведёт для каждого микрофона отдельные настройки.\n" +
            "\n" +
            "Громкость задаётся программно: аппаратные регуляторы громкости у USB-микрофонов\n" +
            "часто не работают, ползунок Windows на них не влияет.\n" +
            "\n" +
            "Уровень сигнала показывает то, что получают программы. В тишине полоса пустая —\n" +
            "это гейт закрывает микрофон.\n" +
            "\n" +
            "Кнопка справа сверху — аппаратное отключение выбранного микрофона (Mute).\n" +
            "\n" +
            "Вернуть всё как было: рядом с файлом настроек лежит его копия «.before-app.txt» —\n" +
            "состояние до первого изменения из этой программы.";

        private readonly string _configPath;
        private readonly bool _designTime;
        private DeviceInfo _device;
        private ComboBox _deviceCombo;
        private readonly List<DeviceInfo> _devices = new List<DeviceInfo>();
        private bool _switching;
        private MicCapture _capture;
        private readonly System.Windows.Forms.Timer _meterTimer = new System.Windows.Forms.Timer();
        private readonly System.Windows.Forms.Timer _saveTimer = new System.Windows.Forms.Timer();
        private readonly System.Windows.Forms.Timer _watchTimer = new System.Windows.Forms.Timer();

        private MicChain _chain;
        private DateTime _lastWriteUtc;
        private bool _updating, _readOnly;
        private int _reopenIn;
        private bool? _mutedShown;
        private string _statusError, _notice;
        private DateTime _noticeUntil;
        private readonly System.Collections.Generic.List<int> _lowCutValues = new System.Collections.Generic.List<int>();

        private MeterControl _meter;
        private Label _connLabel, _levelLabel, _gainValue, _threshValue, _eqValue, _statusLabel;
        private Button _muteButton, _helpButton;
        private TrackBar _gainTrack, _threshTrack, _eqTrack;
        private ComboBox _lowCutCombo, _closeCombo, _eqCombo;
        private CheckBox _gateCheck, _eqCheck;
        private Panel _gateSettings;
        private readonly System.Collections.Generic.List<int> _eqValues = new System.Collections.Generic.List<int>();

        public MainForm(string configPath, bool designTime, DeviceInfo device)
        {
            _configPath = configPath;
            _designTime = designTime;
            _device = device;
            Text = Program.AppTitle;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            AutoScaleMode = AutoScaleMode.Dpi;
            AutoScaleDimensions = new SizeF(96f, 96f);
            Font = new Font("Segoe UI", 9f, FontStyle.Regular, GraphicsUnit.Point);
            BackColor = Color.White;
            ClientSize = new Size(540, 838);
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch (Exception) { }

            BuildUi();
            LoadChainIntoUi();
            _lastWriteUtc = ConfigFile.LastWriteTimeUtc(_device.ChainFile);
            _readOnly = !ConfigFile.DirectoryIsWritable(Path.GetDirectoryName(Path.GetFullPath(_device.ChainFile)));
            UpdateMuteButton();
            RefreshStatus();

            if (_designTime)
            {
                _meter.PushPeak((float)Math.Pow(10, -14.0 / 20));
                _meter.Tick(10);
                SetConnection(true, null);
            }
            else
            {
                _capture = new MicCapture(_device.EndpointId);
                if (_capture.TryOpen()) SetConnection(true, null);
                else { SetConnection(false, _capture.LastError); _reopenIn = 2000; }
            }
            UpdateLevelLabel();

            _meterTimer.Interval = 40;
            _meterTimer.Tick += delegate { OnMeterTick(); };
            _meterTimer.Start();
            _saveTimer.Interval = 250;
            _saveTimer.Tick += delegate { _saveTimer.Stop(); SaveNow(); };
            _watchTimer.Interval = 1000;
            _watchTimer.Tick += delegate { OnWatchTick(); };
            _watchTimer.Start();
        }

        // ---------------------------------------------------------------- layout

        private static Label MakeLabel(string text, Font font, Color color, int x, int y, int w, int h)
        {
            Label l = new Label();
            l.SetBounds(x, y, w, h);
            l.Text = text;
            l.Font = font;
            l.ForeColor = color;
            return l;
        }

        private GroupBox MakeGroup(string title, int x, int y, int w, int h)
        {
            GroupBox g = new GroupBox();
            g.SetBounds(x, y, w, h);
            g.Text = title;
            g.Font = new Font("Segoe UI", 9f, FontStyle.Bold);
            g.ForeColor = Ink;
            g.BackColor = Color.White;
            Controls.Add(g);
            return g;
        }

        private LinkLabel MakeLink(string text, int x, int y, int w)
        {
            LinkLabel l = new LinkLabel();
            l.SetBounds(x, y, w, 18);
            l.Text = text;
            l.Font = new Font("Segoe UI", 8.5f);
            l.LinkArea = new LinkArea(0, text.Length);
            l.LinkBehavior = LinkBehavior.HoverUnderline;
            l.LinkColor = Link;
            l.ActiveLinkColor = Link;
            l.VisitedLinkColor = Link;
            l.Cursor = Cursors.Hand;
            return l;
        }

        private static TrackBar MakeTrack(int min, int max, int x, int y, int w)
        {
            TrackBar t = new TrackBar();
            t.AutoSize = false;
            t.SetBounds(x, y, w, 42);
            t.Minimum = min;
            t.Maximum = max;
            t.TickStyle = TickStyle.None;
            return t;
        }

        private void BuildUi()
        {
            SuspendLayout();
            _updating = true;
            Font fSection = new Font("Segoe UI", 8.5f, FontStyle.Bold);
            Font fBold = new Font("Segoe UI", 9f, FontStyle.Bold);
            Font fValue = new Font("Segoe UI", 13f, FontStyle.Bold);
            Font fSmall = new Font("Segoe UI", 8.25f);

            // header: microphone picker
            _deviceCombo = new ComboBox();
            _deviceCombo.SetBounds(16, 12, 372, 30);
            _deviceCombo.DropDownStyle = ComboBoxStyle.DropDownList;
            _deviceCombo.Font = new Font("Segoe UI", 10f);
            foreach (DeviceInfo d in Devices.ListCapture())
            {
                _devices.Add(d);
                _deviceCombo.Items.Add(d);
            }
            bool listed = false;
            foreach (DeviceInfo d in _devices) if (d.EndpointId == _device.EndpointId) { listed = true; break; }
            if (!listed)
            {
                _devices.Insert(0, _device);
                _deviceCombo.Items.Insert(0, _device);
            }
            // select the list entry with the same endpoint (the _device object itself may be a copy,
            // e.g. the test clone that points at a temporary chain file)
            foreach (DeviceInfo d in _devices)
                if (d.EndpointId == _device.EndpointId) { _deviceCombo.SelectedItem = d; break; }
            _deviceCombo.SelectedIndexChanged += delegate
            {
                if (_updating || _switching) return;
                DeviceInfo d = _deviceCombo.SelectedItem as DeviceInfo;
                if (d != null && d.EndpointId != _device.EndpointId) SwitchDevice(d);
            };
            Controls.Add(_deviceCombo);
            _connLabel = MakeLabel("", fBold, Ok, 16, 46, 372, 18);
            Controls.Add(_connLabel);
            _muteButton = new Button();
            _muteButton.SetBounds(404, 12, 120, 46);
            _muteButton.FlatStyle = FlatStyle.Flat;
            _muteButton.FlatAppearance.BorderSize = 0;
            _muteButton.Font = fBold;
            _muteButton.ForeColor = Color.White;
            _muteButton.Cursor = Cursors.Hand;
            _muteButton.UseVisualStyleBackColor = false;
            _muteButton.Click += delegate { ToggleMute(); };
            Controls.Add(_muteButton);

            // level meter
            Controls.Add(MakeLabel("УРОВЕНЬ СИГНАЛА", fSection, Muted, 16, 92, 300, 16));
            _levelLabel = MakeLabel("тишина", fBold, Ink, 316, 88, 208, 22);
            _levelLabel.TextAlign = ContentAlignment.MiddleRight;
            Controls.Add(_levelLabel);
            _meter = new MeterControl();
            _meter.SetBounds(16, 112, 508, 58);
            Controls.Add(_meter);
            Controls.Add(MakeLabel(
                "Говорите обычным голосом: полоса должна оставаться зелёной.\n" +
                "Жёлтая — близко к перегрузу, красная — перегруз (уменьшите громкость).\n" +
                "Синяя пунктирная отметка — порог гейта.",
                fSmall, Muted, 16, 174, 508, 42));

            // gain
            GroupBox gain = MakeGroup("Громкость микрофона", 16, 222, 508, 122);
            _gainTrack = MakeTrack(-48, 48, 60, 30, 300);
            _gainTrack.ValueChanged += delegate
            {
                if (_updating) return;
                _chain.PreampDb = _gainTrack.Value / 2.0;
                _gainValue.Text = Fmt.Db(_chain.PreampDb);
                ScheduleSave();
            };
            gain.Controls.Add(_gainTrack);
            Label quieter = MakeLabel("тише", fSmall, Muted, 12, 44, 42, 16);
            quieter.TextAlign = ContentAlignment.MiddleRight;
            gain.Controls.Add(quieter);
            gain.Controls.Add(MakeLabel("громче", fSmall, Muted, 364, 44, 52, 16));
            _gainValue = MakeLabel("0,0 дБ", fValue, Ink, 420, 26, 76, 38);
            _gainValue.TextAlign = ContentAlignment.MiddleRight;
            gain.Controls.Add(_gainValue);
            LinkLabel reset = MakeLink("Сбросить на 0", 14, 82, 150);
            reset.LinkClicked += delegate { _gainTrack.Value = 0; };
            gain.Controls.Add(reset);
            gain.Controls.Add(MakeLabel(
                "У этого микрофона аппаратный регулятор не работает,\nпоэтому громкость задаётся здесь — программно.",
                fSmall, Muted, 176, 78, 324, 30));

            // low cut
            GroupBox low = MakeGroup("Срез низких частот", 16, 356, 508, 86);
            _lowCutCombo = new ComboBox();
            _lowCutCombo.SetBounds(14, 28, 150, 24);
            _lowCutCombo.DropDownStyle = ComboBoxStyle.DropDownList;
            _lowCutCombo.Font = Font;
            foreach (int hz in MicChain.LowCutChoices)
            {
                _lowCutCombo.Items.Add(hz == 0 ? "Выключен" : hz + " Гц");
                _lowCutValues.Add(hz);
            }
            _lowCutCombo.SelectedIndex = 3;
            _lowCutCombo.SelectedIndexChanged += delegate
            {
                if (_updating) return;
                _chain.LowCutHz = _lowCutValues[_lowCutCombo.SelectedIndex];
                ScheduleSave();
            };
            low.Controls.Add(_lowCutCombo);
            low.Controls.Add(MakeLabel(
                "Убирает гул, стук по столу и ветер.\nДля низкого голоса не ставьте слишком высоко.",
                fSmall, Muted, 176, 28, 320, 30));

            // equalizer (low voice boost)
            GroupBox eq = MakeGroup("Эквалайзер: приподнять низ голоса", 16, 452, 508, 124);
            _eqCheck = new CheckBox();
            _eqCheck.SetBounds(14, 24, 470, 20);
            _eqCheck.Text = "Приподнять низкие частоты голоса";
            _eqCheck.Font = Font;
            _eqCheck.CheckedChanged += delegate
            {
                if (_updating) return;
                _chain.EqEnabled = _eqCheck.Checked;
                ScheduleSave();
            };
            eq.Controls.Add(_eqCheck);
            eq.Controls.Add(MakeLabel("Частота", fSmall, Ink, 14, 58, 56, 18));
            _eqCombo = new ComboBox();
            _eqCombo.SetBounds(76, 54, 110, 24);
            _eqCombo.DropDownStyle = ComboBoxStyle.DropDownList;
            _eqCombo.Font = Font;
            foreach (int hz in MicChain.EqChoices)
            {
                _eqCombo.Items.Add(hz + " Гц");
                _eqValues.Add(hz);
            }
            _eqCombo.SelectedIndexChanged += delegate
            {
                if (_updating) return;
                _chain.EqHz = _eqValues[_eqCombo.SelectedIndex];
                ScheduleSave();
            };
            eq.Controls.Add(_eqCombo);
            _eqTrack = MakeTrack(0, (int)(MicChain.EqGainMax * 2), 204, 52, 192);
            _eqTrack.ValueChanged += delegate
            {
                if (_updating) return;
                _chain.EqGainDb = _eqTrack.Value / 2.0;
                _eqValue.Text = Fmt.Db(_chain.EqGainDb);
                ScheduleSave();
            };
            eq.Controls.Add(_eqTrack);
            _eqValue = MakeLabel("0,0 дБ", fBold, Ink, 402, 54, 90, 24);
            _eqValue.TextAlign = ContentAlignment.MiddleRight;
            eq.Controls.Add(_eqValue);
            eq.Controls.Add(MakeLabel(
                "Подъём в районе основной частоты голоса. Для низкого голоса обычно\n125–200 Гц, подъём +4…+8 дБ. Слишком много — гудение.",
                fSmall, Muted, 14, 92, 470, 26));

            // gate
            GroupBox gate = MakeGroup("Шумовой гейт", 16, 588, 508, 182);
            _gateCheck = new CheckBox();
            _gateCheck.SetBounds(14, 26, 470, 20);
            _gateCheck.Text = "Выключать микрофон в паузах между фразами";
            _gateCheck.Font = Font;
            _gateCheck.CheckedChanged += delegate
            {
                if (_updating) return;
                _chain.GateEnabled = _gateCheck.Checked;
                _gateSettings.Enabled = _gateCheck.Checked;
                UpdateThresholdMarker();
                ScheduleSave();
            };
            gate.Controls.Add(_gateCheck);

            _gateSettings = new Panel();
            _gateSettings.SetBounds(0, 50, 484, 128);
            _gateSettings.BackColor = Color.White;
            gate.Controls.Add(_gateSettings);
            _gateSettings.Controls.Add(MakeLabel("Порог", fSmall, Ink, 14, 12, 40, 18));
            _threshTrack = MakeTrack(-80, -15, 56, 0, 296);
            _threshTrack.ValueChanged += delegate
            {
                if (_updating) return;
                _chain.GateThreshDb = _threshTrack.Value;
                _threshValue.Text = Fmt.Signed(_chain.GateThreshDb, "0") + " дБ";
                UpdateThresholdMarker();
                ScheduleSave();
            };
            _gateSettings.Controls.Add(_threshTrack);
            _threshValue = MakeLabel("\u221266 дБ", fBold, Ink, 360, 12, 112, 18);
            _threshValue.TextAlign = ContentAlignment.MiddleRight;
            _gateSettings.Controls.Add(_threshValue);
            Label softer = MakeLabel("тише", fSmall, Muted, 56, 40, 140, 15);
            _gateSettings.Controls.Add(softer);
            Label louder = MakeLabel("громче", fSmall, Muted, 212, 40, 140, 15);
            louder.TextAlign = ContentAlignment.MiddleRight;
            _gateSettings.Controls.Add(louder);
            _gateSettings.Controls.Add(MakeLabel("Закрывается через", fSmall, Ink, 14, 72, 146, 18));
            _closeCombo = new ComboBox();
            _closeCombo.SetBounds(164, 68, 200, 24);
            _closeCombo.DropDownStyle = ComboBoxStyle.DropDownList;
            _closeCombo.Font = Font;
            _closeCombo.Items.Add("0,2 секунды (быстро)");
            _closeCombo.Items.Add("0,4 секунды (обычно)");
            _closeCombo.Items.Add("0,7 секунды (медленно)");
            _closeCombo.SelectedIndex = 1;
            _closeCombo.SelectedIndexChanged += delegate
            {
                if (_updating) return;
                int i = _closeCombo.SelectedIndex;
                _chain.CloseIn = (CloseSpeed)i;
                _chain.RawRelease = MicChain.ReleaseValues[i].ToString("0.##", CultureInfo.InvariantCulture);
                ScheduleSave();
            };
            _gateSettings.Controls.Add(_closeCombo);
            _gateSettings.Controls.Add(MakeLabel(
                "Проглатываются начала слов — сдвиньте порог влево (тише).\nМежду фразами слышен шум — вправо (громче).",
                fSmall, Muted, 14, 100, 470, 28));

            // status bar
            _statusLabel = MakeLabel("", fBold, Ok, 16, 786, 464, 20);
            _statusLabel.AutoEllipsis = true;
            Controls.Add(_statusLabel);
            LinkLabel openFile = MakeLink("Открыть файл настроек", 16, 812, 200);
            openFile.LinkClicked += delegate { OpenConfigFolder(); };
            Controls.Add(openFile);
            LinkLabel makeShortcut = MakeLink("Ярлык на рабочий стол", 236, 812, 220);
            makeShortcut.LinkClicked += delegate
            {
                try { Shortcut.Create(); Notify(Ok, "Ярлык «Настройка микрофона» создан на рабочем столе.", 6); }
                catch (Exception ex) { Notify(Bad, "Не удалось создать ярлык: " + ex.Message, 8); }
            };
            Controls.Add(makeShortcut);
            _helpButton = new Button();
            _helpButton.SetBounds(486, 778, 38, 30);
            _helpButton.Text = "?";
            _helpButton.Font = new Font("Segoe UI", 10f, FontStyle.Bold);
            _helpButton.Cursor = Cursors.Hand;
            _helpButton.Click += delegate
            {
                MessageBox.Show(this, HelpText, Program.AppTitle, MessageBoxButtons.OK, MessageBoxIcon.Information);
            };
            Controls.Add(_helpButton);

            ResumeLayout(true);
            _updating = false;
        }

        // ---------------------------------------------------------------- state <-> controls

        private void LoadChainIntoUi()
        {
            _chain = MicChain.Load(_device.ChainFile);
            _updating = true;
            try
            {
                _gainTrack.Value = (int)Math.Round(_chain.PreampDb * 2);
                _gainValue.Text = Fmt.Db(_chain.PreampDb);
                _lowCutCombo.SelectedIndex = IndexOfLowCut(_chain.LowCutHz);
                _gateCheck.Checked = _chain.GateEnabled;
                _gateSettings.Enabled = _chain.GateEnabled;
                _threshTrack.Value = (int)Math.Round(_chain.GateThreshDb);
                _threshValue.Text = Fmt.Signed(_chain.GateThreshDb, "0") + " дБ";
                _closeCombo.SelectedIndex = (int)_chain.CloseIn;
                _eqCheck.Checked = _chain.EqEnabled;
                _eqCombo.SelectedIndex = IndexOfEq(_chain.EqHz);
                _eqTrack.Value = (int)Math.Round(_chain.EqGainDb * 2);
                _eqValue.Text = Fmt.Db(_chain.EqGainDb);
                UpdateThresholdMarker();
            }
            finally { _updating = false; }
        }

        // a frequency that is not in the list (edited by hand) gets its own item so that it is not silently changed
        private int IndexOfLowCut(int hz)
        {
            int i = _lowCutValues.IndexOf(hz);
            if (i >= 0) return i;
            _lowCutCombo.Items.Add(hz + " Гц");
            _lowCutValues.Add(hz);
            return _lowCutValues.Count - 1;
        }

        private int IndexOfEq(int hz)
        {
            int i = _eqValues.IndexOf(hz);
            if (i >= 0) return i;
            _eqCombo.Items.Add(hz + " Гц");
            _eqValues.Add(hz);
            return _eqValues.Count - 1;
        }

        private void UpdateThresholdMarker()
        {
            _meter.ThresholdDb = _gateCheck.Checked ? (float?)_chain.GateThreshDb : null;
        }

        private void ScheduleSave()
        {
            _saveTimer.Stop();
            _saveTimer.Start();
        }

        private void SaveNow()
        {
            try
            {
                bool rebuilt;
                _chain.Save(_device.ChainFile, out rebuilt);
                _lastWriteUtc = ConfigFile.LastWriteTimeUtc(_device.ChainFile);
                _statusError = null;
                string backupName = Path.GetFileName(_device.ChainFile);
                backupName = backupName.Substring(0, backupName.Length - 4) + ".before-app.txt";
                if (rebuilt)
                    Notify(Warn, "Файл настроек был изменён вручную — пересоздан по образцу (копия: " + backupName + ").", 10);
                else
                    Notify(Ok, "Сохранено. Изменения уже действуют.", 3);
            }
            catch (Exception ex)
            {
                _statusError = "Не удалось сохранить: " + ex.Message;
            }
            RefreshStatus();
        }

        // Persistent state line, interrupted by messages shown with Notify() for a few seconds.
        private void RefreshStatus()
        {
            if (_statusError != null) { SetStatus(Bad, _statusError); return; }
            if (!Directory.Exists(Program.ConfigDirectory)) { SetStatus(Warn, "Equalizer APO не установлен — работает только кнопка Mute и индикатор уровня."); return; }
            if (!Devices.IsApRegistered(_device)) { SetStatus(Warn, "Equalizer APO не подключён к этому микрофону — настройки пока не действуют."); return; }
            if (_readOnly) { SetStatus(Warn, "Нет прав на сохранение — запустите программу от имени администратора."); return; }
            if (_notice != null && DateTime.UtcNow < _noticeUntil) return;
            if (!_chain.Parsed) { SetStatus(Muted, "Файл настроек будет создан при первом изменении."); return; }
            SetStatus(Ok, "Сохраняется сразу и действует во всех программах.");
        }

        private void SetStatus(Color color, string text)
        {
            _statusLabel.ForeColor = color;
            _statusLabel.Text = text;
        }

        private void Notify(Color color, string text, int seconds)
        {
            _notice = text;
            _noticeUntil = DateTime.UtcNow.AddSeconds(seconds);
            SetStatus(color, text);
        }

        private void SetConnection(bool connected, string reason)
        {
            _connLabel.ForeColor = connected ? Ok : Bad;
            _connLabel.Text = connected ? "\u25CF микрофон подключён" : "\u25CF микрофон недоступен" + (string.IsNullOrEmpty(reason) ? "" : ": " + reason);
            _connLabel.AutoEllipsis = true;
        }

        private void UpdateMuteButton()
        {
            bool? muted = MicMute.Get(_device.EndpointId);
            if (muted == _mutedShown) return;          // avoid repaints from the polling timer
            _mutedShown = muted;
            bool isMuted = muted == true;
            _muteButton.Text = isMuted ? "Микрофон выключен\nвключить" : "Выключить\nмикрофон";
            _muteButton.BackColor = isMuted ? Color.FromArgb(200, 50, 40) : Color.FromArgb(30, 118, 60);
            _muteButton.FlatAppearance.MouseOverBackColor = isMuted ? Color.FromArgb(222, 72, 62) : Color.FromArgb(40, 142, 74);
        }

        private void ToggleMute()
        {
            bool? current = MicMute.Get(_device.EndpointId);
            if (current == null) { Notify(Bad, "Не удалось обратиться к микрофону: " + MicMute.LastError, 6); return; }
            if (!MicMute.Set(_device.EndpointId, !current.Value)) { Notify(Bad, "Не удалось переключить микрофон: " + MicMute.LastError, 6); return; }
            _mutedShown = null;
            UpdateMuteButton();
            Notify(Ok, current.Value ? "Микрофон включён." : "Микрофон выключен (Mute).", 3);
        }

        private void UpdateLevelLabel()
        {
            if (_meter.Clipped)
            {
                _levelLabel.ForeColor = Bad;
                _levelLabel.Text = "ПЕРЕГРУЗ  " + Fmt.Db(_meter.PeakDb);
            }
            else
            {
                _levelLabel.ForeColor = Ink;
                _levelLabel.Text = _meter.PeakDb <= -80 ? "тишина" : "пик " + Fmt.Db(_meter.PeakDb);
            }
        }

        private void OpenConfigFolder()
        {
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo("explorer.exe", "/select,\"" + _device.ChainFile + "\"");
                psi.UseShellExecute = true;
                Process.Start(psi);
            }
            catch (Exception ex) { Notify(Bad, "Не удалось открыть папку: " + ex.Message, 6); }
        }

        // Switches mute/meter and the whole processing chain to another microphone. On the first switch to a
        // device the Equalizer APO registration and a dedicated chain file are created; the audio service is
        // restarted then (about 4 seconds, playback briefly interrupts).
        private void SwitchDevice(DeviceInfo d)
        {
            if (_switching || d == null || d.EndpointId == _device.EndpointId) return;
            _switching = true;
            _updating = true;
            SetStatus(Muted, "Переключаюсь на «" + d.Name + "», подождите...");
            Application.DoEvents();
            try
            {
                if (_capture != null) { _capture.Close(); _capture.Dispose(); _capture = null; }
                _device = d;
                string attachError = null;
                try
                {
                    Devices.EnsureChainFile(d, _chain == null ? null : _chain.BuildTemplate());
                    if (!Devices.IsApRegistered(d))
                    {
                        attachError = Devices.AttachApo(d);
                        if (attachError == null)
                        {
                            Devices.EnsureConfigSection(d, _configPath);
                            attachError = Devices.RestartAudioService();
                        }
                    }
                    else Devices.EnsureConfigSection(d, _configPath);
                }
                catch (Exception ex) { attachError = ex.Message; }   // e.g. Equalizer APO not installed: mute/meter still work
                LoadChainIntoUi();
                _lastWriteUtc = ConfigFile.LastWriteTimeUtc(d.ChainFile);
                _readOnly = !ConfigFile.DirectoryIsWritable(Path.GetDirectoryName(Path.GetFullPath(d.ChainFile)));
                _capture = new MicCapture(d.EndpointId);
                if (_capture.TryOpen()) SetConnection(true, null);
                else { SetConnection(false, _capture.LastError); _reopenIn = 2000; }
                UpdateMuteButton();
                Devices.SaveSelection(d);
                _statusError = attachError;
                if (attachError == null)
                    Notify(Ok, Devices.IsApRegistered(d) ? "Готово: обработка подключена к «" + d.Name + "»." : "Устройство выбрано, обработка не подключена.", 6);
                else
                    Notify(Warn, "Обработку подключить не удалось: " + attachError, 10);
            }
            finally
            {
                _updating = false;
                _switching = false;
                RefreshStatus();
            }
        }

        // ---------------------------------------------------------------- timers

        private void OnMeterTick()
        {
            if (!_designTime && _capture != null)
            {
                if (_capture.IsOpen)
                {
                    float peak = _capture.Poll();
                    if (peak < 0) { SetConnection(false, _capture.LastError); _reopenIn = 2000; }
                    else _meter.PushPeak(peak);
                }
                else
                {
                    _reopenIn -= _meterTimer.Interval;
                    if (_reopenIn <= 0)
                    {
                        if (_capture.TryOpen()) SetConnection(true, null);
                        else { SetConnection(false, _capture.LastError); _reopenIn = 2000; }
                    }
                }
            }
            _meter.Tick(_meterTimer.Interval);
            UpdateLevelLabel();
        }

        private void OnWatchTick()
        {
            DateTime written = ConfigFile.LastWriteTimeUtc(_device.ChainFile);
            if (written != _lastWriteUtc) { _lastWriteUtc = written; LoadChainIntoUi(); }
            UpdateMuteButton();
            RefreshStatus();
        }

        protected override void OnFormClosed(FormClosedEventArgs e)
        {
            bool savePending = _saveTimer.Enabled;
            _meterTimer.Stop();
            _watchTimer.Stop();
            _saveTimer.Stop();
            if (savePending && !_designTime) SaveNow();      // do not lose a slider moved right before closing
            if (_capture != null) _capture.Dispose();
            base.OnFormClosed(e);
        }

        // ---------------------------------------------------------------- test helpers

        // Drives the real controls against the config path the form was opened with (console build: --uitest,
        // which passes a temporary copy). Returns the number of failed checks.
        public int RunUiSelfTest(Action<bool, string> check)
        {
            int failures = 0;
            Action<bool, string> c = delegate(bool ok, string what) { check(ok, what); if (!ok) failures++; };
            string nl = System.Environment.NewLine;

            // a real window is needed for clicks: show it far off-screen
            StartPosition = FormStartPosition.Manual;
            Location = new Point(-20000, -20000);
            Show();
            Application.DoEvents();

            // 0) the device picker shows the current device by name
            c(_deviceCombo.SelectedIndex >= 0, "device combo has a selection (index " + _deviceCombo.SelectedIndex + ")");
            c(_deviceCombo.Text.Length > 0 && _deviceCombo.Text != _device.EndpointId, "device combo shows a friendly name (got \"" + _deviceCombo.Text + "\")");
            Console.WriteLine("      store read: " + Devices.LastStoreError);

            // 1) the user moves every control; each change must land in the file
            _gainTrack.Value = 10;                 // +5.0 dB
            _lowCutCombo.SelectedIndex = 5;        // 150 Hz
            _gateCheck.Checked = false;
            _threshTrack.Value = -55;
            _closeCombo.SelectedIndex = 0;         // closes in 0.2 s
            Pump(900);
            string t = System.IO.File.ReadAllText(_device.ChainFile, Encoding.UTF8);
            c(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*Preamp: \+5\.0 dB[ \t]*\r?$"), "gain slider -> Preamp: +5.0 dB");
            c(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*Filter 1: ON HP Fc 150 Hz[ \t]*\r?$"), "low cut combo -> Filter 1: ON HP Fc 150 Hz");
            c(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*# VSTPlugin:[^\r\n]*\bThresh 0\.00177[^\r\n]*\bRelease 0\.02\b"), "gate off, threshold -55 dBFS, release 0.02");
            c(!_gateSettings.Enabled, "gate settings greyed out while the gate is off");
            c(_meter.ThresholdDb == null, "threshold marker hidden while the gate is off");
            c(_gainValue.Text == "+5,0 дБ", "gain value label shows +5,0 дБ (got " + _gainValue.Text + ")");

            // 2) the file is edited outside the app: the window must follow within a couple of seconds
            t = System.Text.RegularExpressions.Regex.Replace(t, @"(?m)^(Preamp:)[^\r\n]*", "${1} -3.0 dB");
            System.IO.File.WriteAllText(_device.ChainFile, t, new UTF8Encoding(false));
            Pump(1700);
            c(_gainTrack.Value == -6 && _gainValue.Text == "\u22123,0 дБ", "external edit of the file is picked up (slider now " + _gainTrack.Value + ")");

            // 3) gate back on, reset link
            _gateCheck.Checked = true;
            Pump(600);
            t = System.IO.File.ReadAllText(_device.ChainFile, Encoding.UTF8);
            c(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*VSTPlugin:[^\r\n]*\bThresh 0\.00177"), "gate switched on again in the file");
            c(_gateSettings.Enabled && _meter.ThresholdDb == -55, "gate settings and threshold marker are back");
            _gainTrack.Value = 0;
            Pump(600);
            c(System.Text.RegularExpressions.Regex.IsMatch(System.IO.File.ReadAllText(_device.ChainFile, Encoding.UTF8), @"(?m)^[ \t]*Preamp: 0\.0 dB"), "reset to 0 dB");

            // 3b) equalizer controls
            _eqCheck.Checked = true;
            _eqCombo.SelectedIndex = _eqValues.IndexOf(200);
            _eqTrack.Value = 12;                   // +6.0 dB
            Pump(900);
            t = System.IO.File.ReadAllText(_device.ChainFile, Encoding.UTF8);
            c(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*Filter 2: ON PK Fc 200 Hz Gain \+6\.0 dB Q 0\.80[ \t]*\r?$"), "eq controls -> Filter 2: ON PK Fc 200 Hz Gain +6.0 dB");
            _eqCheck.Checked = false;
            Pump(600);
            t = System.IO.File.ReadAllText(_device.ChainFile, Encoding.UTF8);
            c(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*Filter 2: OFF PK Fc 200 Hz Gain \+6\.0 dB"), "eq unchecked -> OFF, gain kept in the file");
            _eqTrack.Value = 0;

            // 3c) the extended ranges requested by the user: threshold down to -15 dBFS, low cut up to 500 Hz
            _threshTrack.Value = -15;
            _lowCutCombo.SelectedIndex = _lowCutValues.IndexOf(500);
            Pump(900);
            t = System.IO.File.ReadAllText(_device.ChainFile, Encoding.UTF8);
            c(_threshValue.Text == "\u221215 дБ", "threshold label shows \u221215 дБ (got " + _threshValue.Text + ")");
            c(System.Text.RegularExpressions.Regex.IsMatch(t, @"VSTPlugin:[^\r\n]*\bThresh 0\.1778"), "threshold -15 dBFS written as 0.1778...");
            c(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*Filter 1: ON HP Fc 500 Hz[ \t]*\r?$"), "low cut combo -> 500 Hz");
            _threshTrack.Value = -55;
            _lowCutCombo.SelectedIndex = _lowCutValues.IndexOf(150);
            Pump(600);

            // 4) the mute button switches the hardware mute and restores it
            bool? before = MicMute.Get(_device.EndpointId);
            if (before.HasValue)
            {
                _muteButton.PerformClick();
                Pump(100);
                bool? after = MicMute.Get(_device.EndpointId);
                _muteButton.PerformClick();
                Pump(100);
                c(after == !before.Value && MicMute.Get(_device.EndpointId) == before.Value, "mute button toggles the hardware mute (" + (after == true ? "muted" : "unmuted") + ") and restores it");
            }
            else c(false, "mute state is not readable: " + MicMute.LastError);

            // 5) the level meter has been running on the real microphone during all of this
            c(_capture != null && _capture.IsOpen, "level capture is running (" + (_capture != null && _capture.IsOpen ? "open" : _capture == null ? "none" : _capture.LastError) + ")");
            Console.WriteLine("      status line: " + _statusLabel.Text + nl + "      connection:   " + _connLabel.Text);
            Close();
            return failures;
        }

        private static void Pump(int milliseconds)
        {
            DateTime until = DateTime.UtcNow.AddMilliseconds(milliseconds);
            while (DateTime.UtcNow < until) { Application.DoEvents(); System.Threading.Thread.Sleep(15); }
            Application.DoEvents();
        }

        // Draws the whole window into a PNG without showing it on screen (used for layout checks).
        public void RenderToPng(string path)
        {
            StartPosition = FormStartPosition.Manual;
            Location = new Point(-20000, -20000);
            Show();
            Application.DoEvents();
            using (Bitmap bmp = new Bitmap(Width, Height))
            {
                DrawToBitmap(bmp, new Rectangle(0, 0, Width, Height));
                bmp.Save(path, System.Drawing.Imaging.ImageFormat.Png);
            }
            Close();
        }
    }
}
