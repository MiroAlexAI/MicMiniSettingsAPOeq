using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

namespace MicMiniSettings
{
    // Horizontal peak-level meter in dBFS (-60..0) with peak hold and an optional gate threshold marker.
    internal sealed class MeterControl : Control
    {
        private const float MinDb = -80f, MaxDb = 0f, ClipDb = -1f;   // -80..0: covers the whole gate threshold range
        private static readonly Color Back = Color.FromArgb(27, 31, 36);
        private static readonly Color[] ZoneDim =
        {
            Color.FromArgb(46, 58, 66),     // below -30: quiet
            Color.FromArgb(30, 84, 54),     // -30..-6: good
            Color.FromArgb(96, 78, 24),     // -6..-1: close to clipping
            Color.FromArgb(104, 40, 40),    // above -1: clipping
        };
        private static readonly Color[] ZoneLit =
        {
            Color.FromArgb(92, 160, 120), Color.FromArgb(61, 220, 132), Color.FromArgb(255, 215, 64), Color.FromArgb(255, 82, 82),
        };

        private float _levelDb = MinDb, _peakDb = MinDb, _peakHoldMs, _clipMs;
        private float? _thresholdDb;
        private bool _clipped;

        public MeterControl()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            BackColor = Color.White;
        }

        public float? ThresholdDb { get { return _thresholdDb; } set { _thresholdDb = value; Invalidate(); } }
        public float PeakDb { get { return _peakDb; } }
        public bool Clipped { get { return _clipped && _clipMs > 0; } }

        public void PushPeak(float linear)
        {
            if (linear <= 0) return;
            float db = (float)(20 * Math.Log10(linear));
            if (db > _levelDb) _levelDb = db;
            if (db > _peakDb) { _peakDb = db; _peakHoldMs = 1200; }
            if (linear >= Math.Pow(10, ClipDb / 20)) { _clipped = true; _clipMs = 4000; }
        }

        public void Tick(float dtMs)
        {
            _levelDb = Math.Max(MinDb, _levelDb - 0.045f * dtMs);          // falls with about 45 dB per second
            if (_peakHoldMs > 0) _peakHoldMs -= dtMs;
            else _peakDb = Math.Max(MinDb, _peakDb - 0.03f * dtMs);
            if (_clipMs > 0) _clipMs -= dtMs;
            Invalidate();
        }

        private static float X(Rectangle bar, float db)
        {
            float t = (db - MinDb) / (MaxDb - MinDb);
            if (t < 0) t = 0; if (t > 1) t = 1;
            return bar.Left + t * bar.Width;
        }

        private static GraphicsPath Round(RectangleF r, float radius)
        {
            GraphicsPath p = new GraphicsPath();
            float d = radius * 2;
            p.AddArc(r.Left, r.Top, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Top, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.Left, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            Rectangle r = ClientRectangle;
            RectangleF outer = new RectangleF(r.Left, r.Top, r.Width - 1, r.Height - 1);
            Rectangle bar = new Rectangle(r.Left + 8, r.Top + 8, r.Width - 16, r.Height - 30);
            RectangleF barF = new RectangleF(bar.Left, bar.Top, bar.Width - 1, bar.Height - 1);

            using (GraphicsPath p = Round(outer, 5f))
                g.FillPath(new SolidBrush(Back), p);

            g.SetClip(Round(barF, 3f));
            float[] edges = { MinDb, -30f, -6f, ClipDb, MaxDb };
            for (int i = 0; i < 4; i++)
                g.FillRectangle(new SolidBrush(ZoneDim[i]), X(bar, edges[i]), bar.Top, X(bar, edges[i + 1]) - X(bar, edges[i]), bar.Height);

            if (_levelDb > MinDb)
            {
                int zone = _levelDb >= ClipDb ? 3 : _levelDb >= -6 ? 2 : _levelDb >= -30 ? 1 : 0;
                g.FillRectangle(new SolidBrush(ZoneLit[zone]), bar.Left, bar.Top, X(bar, _levelDb) - bar.Left, bar.Height);
            }
            if (_peakDb > MinDb)
                using (Pen pen = new Pen(Color.White, 2f))
                    g.DrawLine(pen, X(bar, _peakDb), bar.Top, X(bar, _peakDb), bar.Bottom + 1);
            g.ResetClip();

            if (_thresholdDb.HasValue)
                using (Pen pen = new Pen(Color.FromArgb(130, 215, 255), 1.5f))
                {
                    pen.DashStyle = DashStyle.Dash;
                    float x = X(bar, _thresholdDb.Value);
                    g.DrawLine(pen, x, bar.Top - 3, x, bar.Bottom + 1);
                }

            using (Pen pen = new Pen(Color.FromArgb(70, 80, 90), 1f))
                g.DrawPath(pen, Round(barF, 3f));

            using (Font f = new Font("Segoe UI", 7.5f))
            using (SolidBrush b = new SolidBrush(Color.FromArgb(150, 156, 160)))
            {
                int[] ticks = { -80, -60, -40, -20, 0 };
                foreach (int t in ticks)
                {
                    string s = t == 0 ? "0 дБ" : t.ToString();
                    SizeF sz = g.MeasureString(s, f);
                    float x = X(bar, t) - sz.Width / 2;
                    if (t == 0) x = bar.Right - sz.Width;            // keep the end labels inside the control
                    if (t == ticks[0]) x = bar.Left;
                    g.DrawString(s, f, b, x, bar.Bottom + 4);
                }
            }
            base.OnPaint(e);
        }
    }
}
