#!/bin/bash
set -eu

sock=${1:?}
window=${2:?}
action=${3:-toggle}
[[ -S $sock && $window =~ ^@[0-9]+$ ]] || exit 1

# 按最近使用顺序查找收起浮窗后应聚焦的平铺窗格
fmt='#{pane_id} #{pane_floating_flag} #{pane_active} #{pane_x} #{pane_width} #{window_width} #{!=:#{pane-border-lines},none} #{pane_modal_flag} #{@float_restore}'
panes=$(tmux -S "$sock" list-panes -t "$window" -r -O activity -F "$fmt")
tile='' restore_focus='' active_float=0
hide=() show=()
while read -r id floating active x width cols border modal saved; do
  ((modal)) && exit 0
  if ((!floating)); then
    tile=${tile:-$id}
    continue
  fi

  ((active)) && active_float=1
  if [[ $saved =~ ^(-?[0-9]+):([01])$ ]]; then
    left=${BASH_REMATCH[1]}
    [[ ${BASH_REMATCH[2]} == 1 ]] && restore_focus=$id
    rightmost=$((cols - width - border))
    ((left > rightmost)) && left=$rightmost
    show+=(move-pane -t "$id" "-R$((left - x))" \; set-option -pu -t "$id" @float_restore \;)
  else
    # 保存原列和焦点状态，连同边框一起移到左侧屏幕外
    hide+=(set-option -p -t "$id" @float_restore "$x:$active" \; move-pane -t "$id" "-L$((x + width + 1))" \;)
  fi
done <<<"$panes"

if ((${#show[@]})); then
  if [[ $action == toggle && $active_float == 0 && -n $restore_focus ]]; then
    show+=(select-pane -t "$restore_focus" \;)
  fi
  tmux -S "$sock" "${show[@]}"
elif [[ $action == toggle && -n $tile && ${#hide[@]} -gt 0 ]]; then
  ((active_float)) && hide=(select-pane -t "$tile" \; "${hide[@]}")
  tmux -S "$sock" "${hide[@]}"
fi
